import Foundation
import Observation
import SwiftUI
import UIKit
import PhotosUI
import Photos
import CoreLocation
@preconcurrency import AVFoundation

/// View-model for single-file and batch minamise / strip-metadata jobs.
@MainActor
@Observable
final class MinamiseViewModel {

    enum SourceType: Sendable { case files; case photos }

    // MARK: State — selection & settings

    var jobs: [BatchJob] = []
    var sourceType: SourceType = .files
    var profileKind: EncodingProfile.Kind = .highEfficiency
    var qualityFraction: Double = 0.5
    var stripMetadata: Bool = false
    var progress: EncodingProgress = .idle {
        didSet {
            refreshETA()
            reportBackgroundProgress()
        }
    }
    var isEncoding = false
    /// Seconds left for the running encode; nil until ~5% progress.
    var etaSeconds: TimeInterval?
    var errorMessage: String?
    var errorLog: String?
    var pendingExportURL: URL?
    var savedToPhotos = false
    var resultBytes: Int64?
    var sizeEstimate: MediaImporter.SizeEstimate?
    var batchCompletedCount = 0
    var batchFailedCount = 0
    var destination: Destination = .general {
        didSet { targetFileSizeMB = destination.targetFileSizeMB }
    }
    var saveDestination: SaveDestination = .automatic {
        didSet {
            UserDefaults.standard.set(
                saveDestination.rawValue,
                forKey: SaveDestination.storageKey
            )
        }
    }
    var totalSavedDisplay: String = SavingsTracker.savedDisplay
    var totalFilesDisplay: Int = SavingsTracker.totalFiles
    var totalInputDisplay: String = MinamiseViewModel.inputDisplay(SavingsTracker.totalInputBytes)

    /// 0...1 share of processed input that was saved, for the dashboard gauge.
    var savingsFraction: Double {
        SavingsTracker.savedFraction(
            savedBytes: SavingsTracker.totalSavedBytes,
            inputBytes: SavingsTracker.totalInputBytes
        )
    }

    var savingsPercentDisplay: String {
        savingsFraction.formatted(.percent.precision(.fractionLength(0)))
    }
    var trimStart: Double = 0
    var trimEnd: Double = 0
    var targetFileSizeMB: Double = 0  // 0 = no target
    var savedBatchPresets: [BatchPreset] = []
    var multiOutputKinds: [EncodingProfile.Kind] = []  // empty = single output

    /// Outputs produced by a multi-output run (kept out of the input queue).
    var multiOutputResults: [BatchJob] = []

    /// Photos picker selection. The view triggers `importPhotos` via onChange.
    var photosItems: [PhotosPickerItem] = []

    // MARK: Derived

    var sourceURL: URL? { jobs.first?.sourceURL }
    var sourceBytes: Int64? {
        jobs.reduce(Int64(0)) { $0 + ($1.sourceBytes ?? 0) }
    }
    var resultURL: URL? {
        get { jobs.count == 1 ? jobs.first?.resultURL : nil }
        set {
            guard jobs.count == 1, let newValue else { return }
            jobs[0].resultURL = newValue
        }
    }
    var isBatch: Bool { jobs.count > 1 }
    var jobCount: Int { jobs.count }
    var progressFraction: Double { progress.fraction }
    var progressMessage: String? { progress.message }

    /// Human-readable ETA for the action bar. Minutes only — seconds jitter.
    var etaDisplay: String? {
        guard isEncoding, let eta = etaSeconds else { return nil }
        if eta < 60 { return String(localized: "Less than 1 min left") }
        let minutes = max(1, Int((eta / 60).rounded()))
        return String(format: String(localized: "About %lld min left"), Int64(minutes))
    }

    /// Encoder speed multiplier (e.g. "1.7×") when the engine reports one.
    var speedDisplay: String? {
        guard isEncoding, let speed = progress.speed, speed > 0, speed.isFinite else {
            return nil
        }
        return speed.formatted(.number.precision(.fractionLength(1))) + "×"
    }

    /// Single type if all jobs agree; nil if mixed/empty.
    var detectedMediaType: EncodingProfile.MediaType? {
        let types = Set(jobs.compactMap(\.mediaType))
        return types.count == 1 ? types.first : nil
    }

    var selectedProfile: EncodingProfile { profile(for: profileKind) }

    /// Current settings applied to one preset. Options a preset doesn't support are
    /// left out: their controls are hidden, so a leftover value would act unseen.
    private func profile(for kind: EncodingProfile.Kind) -> EncodingProfile {
        var p = EncodingProfile.preset(for: kind)
        p.qualityCRF = kind.crf(for: qualityFraction)
        p.stripMetadata = kind.isStripOnly ? true : stripMetadata
        // Destination resolution only applies to re-encoding, never stream copy.
        p.maxResolution = kind.isStripOnly ? 0 : destination.maxResolution
        if kind.supportsTrim {
            p.trimStart = trimStart
            p.trimEnd = trimEnd
        }
        if kind.supportsTargetSize {
            p.targetFileSizeBytes = Int64(targetFileSizeMB * 1_000_000)
        }
        p.sourceDurationSeconds = durationSeconds
        return p
    }

    // MARK: Binding-friendly selections

    /// Selection projected for the profile picker; keeps the side effects in one place.
    var selectedKind: EncodingProfile.Kind {
        get { profileKind }
        set { didSelectProfile(newValue) }
    }

    /// Selection projected for the destination picker.
    var selectedDestination: Destination {
        get { destination }
        set { applyDestination(newValue) }
    }

    /// Target-size toggle state (the slider needs a concrete MB value).
    var targetSizeEnabled: Bool {
        get { targetFileSizeMB > 0 }
        set { targetFileSizeMB = newValue ? 10 : 0 }
    }

    var canStart: Bool {
        // Starting mid-import would leave the files still being copied out of the queue.
        guard !jobs.isEmpty, !isEncoding, activeImports == 0, selectedProfile.hasValidTrim else { return false }
        return jobs.allSatisfy { FileManager.default.fileExists(atPath: $0.sourceURL.path) }
    }

    /// Label for the sticky primary action.
    var startButtonTitle: String {
        if profileKind.isStripOnly {
            return isBatch
                ? String(localized: "Strip Metadata") + " (\(jobCount))"
                : String(localized: "Strip Metadata")
        }
        return isBatch
            ? String(localized: "Start Batch") + " (\(jobCount))"
            : String(localized: "Start Minamising")
    }

    var batchProgressLabel: String {
        guard isEncoding || batchCompletedCount + batchFailedCount > 0 else { return "" }
        let done = batchCompletedCount + batchFailedCount
        return "\(done)/\(jobs.count)"
    }

    /// Completed inputs plus any multi-output results, for the results list.
    var batchResults: [BatchJob] {
        jobs.filter { $0.status == .succeeded && $0.resultURL != nil } + multiOutputResults
    }

    /// One input with one output gets the detailed section, with the comparison.
    var showsResultsList: Bool {
        !batchResults.isEmpty && (isBatch || !multiOutputResults.isEmpty)
    }

    // MARK: Private

    private var encodeTask: Task<Void, Never>?
    private var encodeStartedAt: Date?
    private var activeImports = 0
    private var isConsumingSharedImport = false
    private var sharedImportPending = false
    @ObservationIgnored private var savingsObserver: Task<Void, Never>?
    private var activeEngine: (any MediaEncoderProtocol)?
    private let encodeLifecycle = EncodeLifecycle()
    /// Replaceable so tests don't need Photos access.
    @ObservationIgnored var photosSaver: (URL) async -> String? = MinamiseViewModel.addToPhotos
    @ObservationIgnored var availableBytes: () -> Int64? = MediaImporter.availableBytes
    var durationSeconds: Double?
    var sourcePixelSize: CGSize?
    var sourceFrameRate: Double?
    var sourceHDR: HDRKind?

    init() {
        if let raw = UserDefaults.standard.string(forKey: SaveDestination.storageKey),
           let saved = SaveDestination(rawValue: raw) {
            saveDestination = saved
        }
        loadBatchPresets()
        observeSavings()
        // Housekeeping touches the filesystem; keep launch responsive.
        Task.detached(priority: .utility) {
            MediaImporter.cleanupStaleFiles()
            SharedImport.cleanupInbox()
        }
    }

    private func observeSavings() {
        savingsObserver = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: SavingsTracker.didChange) {
                guard let self else { return }
                self.totalSavedDisplay = SavingsTracker.savedDisplay
                self.totalFilesDisplay = SavingsTracker.totalFiles
                self.totalInputDisplay = Self.inputDisplay(SavingsTracker.totalInputBytes)
            }
        }
    }

    /// Re-read persisted totals. Also covers snapshot seeding, which writes
    /// defaults after the view model has already been created.
    func refreshSavingsDisplays() {
        totalSavedDisplay = SavingsTracker.savedDisplay
        totalFilesDisplay = SavingsTracker.totalFiles
        totalInputDisplay = Self.inputDisplay(SavingsTracker.totalInputBytes)
    }

    private static func inputDisplay(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 KB" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    // MARK: - Batch presets

    func saveCurrentAsPreset(name: String) {
        let preset = BatchPreset(
            name: name,
            profileKind: profileKind.rawValue,
            qualityFraction: qualityFraction,
            destination: destination.rawValue,
            stripMetadata: stripMetadata
        )
        savedBatchPresets.append(preset)
        persistBatchPresets()
    }

    func applyBatchPreset(_ preset: BatchPreset) {
        if let kind = EncodingProfile.Kind(rawValue: preset.profileKind) {
            profileKind = kind
        }
        qualityFraction = preset.qualityFraction
        if let dest = Destination(rawValue: preset.destination) {
            destination = dest
        }
        stripMetadata = preset.stripMetadata
        Haptics.selection()
        recalculateEstimate()
    }

    func deleteBatchPreset(_ preset: BatchPreset) {
        savedBatchPresets.removeAll { $0.id == preset.id }
        persistBatchPresets()
    }

    private func persistBatchPresets() {
        if let data = try? JSONEncoder().encode(savedBatchPresets) {
            UserDefaults.standard.set(data, forKey: "minamise.batchPresets")
        }
    }

    private func loadBatchPresets() {
        guard let data = UserDefaults.standard.data(forKey: "minamise.batchPresets"),
              let presets = try? JSONDecoder().decode([BatchPreset].self, from: data)
        else { return }
        savedBatchPresets = presets
    }

    /// Apply a destination preset — sets quality + resolution + suggested codec.
    func applyDestination(_ dest: Destination) {
        destination = dest
        // GIF quality is palette size, not destination quality curve.
        if profileKind != .convertToGIF {
            qualityFraction = dest.qualityFraction
        }
        if dest != .general && dest != .original {
            if let type = detectedMediaType, type == .video, profileKind != .convertToGIF {
                profileKind = dest.suggestedVideoKind
            }
        }
        Haptics.selection()
        recalculateEstimate()
    }

    /// Call when the user picks a profile from the UI.
    func didSelectProfile(_ kind: EncodingProfile.Kind) {
        profileKind = kind
        if kind == .convertToGIF {
            // Best GIF defaults: full palette, keep resolution high.
            qualityFraction = 1.0
            if destination.maxResolution > 0 && destination.maxResolution < 720 {
                destination = .original
            }
        }
        Haptics.selection()
        recalculateEstimate()
    }

    static func qualityLabel(for fraction: Double) -> String {
        EncodingProfile.Kind.label(for: fraction)
    }

    func copyErrorLog() {
        // Prefer full diagnostics report; fall back to last error blob.
        let report = Diagnostics.shared.exportReport()
        if let log = errorLog, !log.isEmpty {
            UIPasteboard.general.string = report + "\n\n=== Last Error ===\n" + Diagnostics.redact(log)
        } else {
            UIPasteboard.general.string = report
        }
    }

    /// Shareable diagnostics file URL (caller presents share sheet).
    func makeDiagnosticsFile() throws -> URL {
        try Diagnostics.shared.exportReportFile()
    }

    /// Kept for tests and call sites; delegates to shared detector.
    nonisolated static func detectMediaType(_ url: URL) -> EncodingProfile.MediaType? {
        MediaImporter.MediaTypeDetector.detect(url)
    }

    // MARK: - Share Extension

    func handleOpenURL(_ url: URL) {
        guard url.scheme == SharedImport.urlScheme else { return }
        if url.host == SharedImport.importHost {
            Task { await consumePendingSharedImportIfNeeded() }
        }
    }

    func consumePendingSharedImportIfNeeded() async {
        guard !isConsumingSharedImport else {
            sharedImportPending = true
            return
        }
        isConsumingSharedImport = true
        defer {
            isConsumingSharedImport = false
            if sharedImportPending {
                sharedImportPending = false
                Task { await self.consumePendingSharedImportIfNeeded() }
            }
        }

        await consumePendingSharedImportOnce()
    }

    private func consumePendingSharedImportOnce() async {
        // Shared files wait in the App Group inbox; startEncoding picks them up after.
        guard !isEncoding else { return }
        activeImports += 1
        defer { activeImports -= 1 }

        let pending = SharedImport.consumePendingItems()
        guard !pending.isEmpty else { return }

        let photoExtensions: Set<String> = [
            "mov", "mp4", "m4v", "heic", "heif", "jpg", "jpeg", "png", "dng", "tif", "tiff",
        ]
        let allPhotos = pending.allSatisfy {
            photoExtensions.contains($0.url.pathExtension.lowercased())
        }
        sourceType = allPhotos ? .photos : .files
        errorMessage = nil

        var stagedJobs: [BatchJob] = []
        var failures = 0

        for item in pending {
            do {
                let staged = try await MediaImporter.stage(item.url)
                try? FileManager.default.removeItem(at: item.url)
                stagedJobs.append(BatchJob(sourceURL: staged, displayName: item.displayName))
            } catch {
                failures += 1
                try? FileManager.default.removeItem(at: item.url)
            }
        }

        guard !stagedJobs.isEmpty else {
            errorMessage = String(localized: "Couldn't import shared file")
            return
        }

        if jobs.isEmpty {
            replaceJobs(with: stagedJobs)
        } else {
            addJobs(stagedJobs)
        }

        if failures > 0 {
            errorMessage = String(localized: "Couldn't import some shared files.")
        }

        let readyMessage = stagedJobs.count == 1
            ? String(localized: "Shared file ready")
            : String(localized: "\(stagedJobs.count) shared files ready")
        progress = .running(fraction: 0, message: readyMessage)
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if progress.message == readyMessage {
                progress = .idle
            }
        }
    }

    // MARK: - Import

    func handleImportedURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        sourceType = .files
        errorMessage = nil
        Task { await importURLs(urls) }
    }

    /// Stages away from the main actor - copying a large video can take seconds.
    private func importURLs(_ urls: [URL]) async {
        activeImports += 1
        defer { activeImports -= 1 }

        var stagedJobs: [BatchJob] = []
        for url in urls {
            do {
                let staged = try await MediaImporter.stage(url)
                stagedJobs.append(BatchJob(sourceURL: staged, displayName: url.lastPathComponent))
            } catch {
                errorMessage = String(localized: "Couldn't import")
                    + " \(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
        guard !stagedJobs.isEmpty else { return }
        if jobs.isEmpty {
            replaceJobs(with: stagedJobs)
        } else {
            addJobs(stagedJobs)
        }
    }

    /// Append to the current queue instead of replacing it.
    private func addJobs(_ newJobs: [BatchJob]) {
        guard !isEncoding else { return }
        errorMessage = nil
        pendingExportURL = nil
        jobs.append(contentsOf: newJobs)
        syncDerivedFromJobs()
        if detectedMediaType == nil, jobs.count > 1 {
            // Mixed source types only work with the universal preset.
            profileKind = .stripMetadataOnly
        }
        recalculateEstimate()
        if durationSeconds == nil {
            loadDurationForFirstJob()
        }
    }

    func handleImporterError(_ error: Error) {
        if (error as NSError).code != NSUserCancelledError {
            errorMessage = error.localizedDescription
        }
    }

    func removeJob(id: UUID) {
        guard !isEncoding else { return }
        jobs.filter { $0.id == id }.forEach { MediaImporter.discardStagedInput($0.sourceURL) }
        jobs.removeAll { $0.id == id }
        syncDerivedFromJobs()
        recalculateEstimate()
        loadDurationForFirstJob()
    }

    func clearJobs() {
        guard !isEncoding else { return }
        jobs.forEach { MediaImporter.discardStagedInput($0.sourceURL) }
        replaceJobs(with: [])
    }

    func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        sourceType = .photos
        errorMessage = nil
        progress = .running(fraction: 0, message: String(localized: "Loading from Photos…"))
        activeImports += 1
        Task {
            defer { activeImports -= 1 }
            var staged: [BatchJob] = []
            for item in items {
                if let file = await MediaImporter.persistPhotosPickerItem(item),
                   FileManager.default.fileExists(atPath: file.url.path) {
                    staged.append(BatchJob(sourceURL: file.url, displayName: file.name))
                }
            }
            if staged.isEmpty {
                errorMessage = String(localized: "Couldn't load from Photos. Try Files, or fewer items.")
                progress = .idle
            } else {
                if jobs.isEmpty {
                    replaceJobs(with: staged)
                } else {
                    addJobs(staged)
                }
                progress = .idle
            }
            photosItems = []
        }
    }

    private func replaceJobs(with newJobs: [BatchJob]) {
        jobs = newJobs
        resultReset()
        syncDerivedFromJobs()
        // Smart defaults: auto-pick profile based on source properties.
        if let type = detectedMediaType {
            applySmartDefaults(for: type)
        } else if newJobs.count > 1 {
            // Mixed batch → strip-only is the safe default.
            profileKind = .stripMetadataOnly
        }
        recalculateEstimate()
        loadDurationForFirstJob()
    }

    /// Auto-select profile + quality + destination based on source media.
    private func applySmartDefaults(for type: EncodingProfile.MediaType) {
        switch type {
        case .video:
            // Check resolution of first video to pick HEVC vs H.264.
            // Don't override if user already chose GIF / a specific tool.
            if profileKind == .convertToGIF {
                qualityFraction = 1.0  // full 256-colour palette for GIF
                destination = .original
                break
            }
            if let url = jobs.first?.sourceURL {
                let asset = AVURLAsset(url: url)
                Task { [weak self] in
                    guard let self else { return }
                    if let track = try? await asset.loadTracks(withMediaType: .video).first,
                       let size = try? await track.load(.naturalSize) {
                        let longest = max(size.width, size.height)
                        await MainActor.run {
                            if longest >= 1920 {
                                self.profileKind = .highEfficiency
                            } else {
                                self.profileKind = .maxCompatibility
                            }
                        }
                    }
                }
            } else {
                profileKind = .highEfficiency
            }
        case .image:
            // Screenshots → JPEG; photos → HEIC.
            // Staging renames the file, so match the original name.
            if let name = jobs.first?.displayName,
               name.lowercased().contains("screenshot") {
                profileKind = .convertToJPEG
            } else {
                profileKind = .convertToHEIC
            }
        case .audio:
            profileKind = .convertToMP3
        }
        // Reset destination to general for new sources.
        destination = .general
        qualityFraction = destination.qualityFraction
    }

    private func syncDerivedFromJobs() {
        // These describe one specific file, so they must not outlive a queue change.
        trimStart = 0
        trimEnd = 0
        multiOutputKinds = []
        if jobs.isEmpty {
            durationSeconds = nil
            sourcePixelSize = nil
            sourceFrameRate = nil
            sourceHDR = nil
            sizeEstimate = nil
        }
    }

    private func resultReset() {
        errorMessage = nil
        errorLog = nil
        pendingExportURL = nil
        savedToPhotos = false
        resultBytes = nil
        batchCompletedCount = 0
        batchFailedCount = 0
        multiOutputResults = []
        progress = .idle
        etaSeconds = nil
        encodeStartedAt = nil
        for i in jobs.indices {
            jobs[i].status = .pending
            jobs[i].progressFraction = 0
            jobs[i].resultURL = nil
            jobs[i].errorMessage = nil
        }
    }

    private func loadDurationForFirstJob() {
        durationSeconds = nil
        sourcePixelSize = nil
        sourceFrameRate = nil
        sourceHDR = nil
        guard let url = jobs.first?.sourceURL else { return }
        Task {
            let asset = AVURLAsset(url: url)
            do {
                let dur = try await asset.load(.duration)
                if dur.isValid, dur.value != 0 {
                    let secs = CMTimeGetSeconds(dur)
                    if secs.isFinite, secs > 0 { durationSeconds = secs }
                }
                if let track = try? await asset.loadTracks(withMediaType: .video).first,
                   let size = try? await track.load(.naturalSize),
                   let transform = try? await track.load(.preferredTransform) {
                    let rect = CGRect(origin: .zero, size: size).applying(transform)
                    sourcePixelSize = CGSize(width: abs(rect.width), height: abs(rect.height))
                    sourceFrameRate = (try? await track.load(.nominalFrameRate)).map(Double.init)

                    if let formats = try? await track.load(.formatDescriptions) {
                        sourceHDR = HDRDetector.kind(for: formats)
                    }
                }
            } catch {}
            recalculateEstimate()
        }
    }

    // MARK: - Estimate

    func recalculateEstimate() {
        sizeEstimate = estimate(for: selectedProfile)
    }

    private func estimate(for profile: EncodingProfile) -> MediaImporter.SizeEstimate? {
        guard let bytes = sourceBytes, bytes > 0 else { return nil }
        return MediaImporter.estimateSize(
            currentBytes: bytes,
            currentURL: sourceURL,
            profile: profile,
            // These come from the first file and can't describe a whole batch.
            durationSeconds: isBatch ? nil : durationSeconds,
            sourcePixelSize: isBatch ? nil : sourcePixelSize,
            sourceFrameRate: isBatch ? nil : sourceFrameRate
        )
    }

    /// Expected size of everything the next run writes.
    private var neededBytes: Int64 {
        let profiles = multiOutputKinds.isEmpty ? [selectedProfile] : multiOutputKinds.map(profile(for:))
        return profiles.reduce(0) { $0 + (estimate(for: $1)?.estimatedBytes ?? sourceBytes ?? 0) }
    }

    // MARK: - Encoding (single + batch)

    func startEncoding() {
        guard canStart else { return }
        if let message = MediaImporter.spaceError(needed: neededBytes, available: availableBytes()) {
            errorMessage = message
            Haptics.error()
            return
        }
        resultReset()
        isEncoding = true
        Haptics.start()
        // Videos are the encodes long enough to outlive a background grace
        // period; ask for the completion banner only when one starts.
        if detectedMediaType == .video {
            EncodeNotifications.requestAuthorizationIfNeeded()
        }
        encodeTask = Task { [weak self] in
            guard let self else { return }
            if multiOutputKinds.isEmpty {
                await runBatch()
            } else {
                await runMultiOutput()
            }
            postCompletionIfNeeded()
            // Files shared mid-encode. A pending save dialog goes first; closing it
            // or returning to the app imports them instead.
            if pendingExportURL == nil {
                await consumePendingSharedImportIfNeeded()
            }
        }
    }

    /// `isEncoding` stays true until the run has unwound: it still indexes `jobs`,
    /// so the queue must not change and no new run may start before that.
    func cancelEncoding() {
        activeEngine?.cancel()
        encodeTask?.cancel()
        progress = .cancelled()
        for i in jobs.indices where jobs[i].status == .pending || jobs[i].status == .running {
            jobs[i].status = .cancelled
        }
    }

    private func beginLifecycle() {
        encodeLifecycle.begin(isLong: detectedMediaType == .video) { [weak self] in
            self?.cancelEncoding()
        }
    }

    private func reportBackgroundProgress() {
        guard isEncoding, progress.phase == .running else { return }
        // Each extra output restarts `progress` at zero.
        let outputs = Double(max(1, multiOutputKinds.count))
        let done = multiOutputKinds.isEmpty ? 0 : Double(batchCompletedCount + batchFailedCount)
        encodeLifecycle.update((done + progress.fraction) / outputs)
    }

    private func runBatch() async {
        encodeStartedAt = .now
        beginLifecycle()
        batchCompletedCount = 0
        batchFailedCount = 0
        defer {
            isEncoding = false
            activeEngine = nil
            encodeLifecycle.end(success: !Task.isCancelled)
            encodeTask = nil
        }

        let profile = selectedProfile

        for index in jobs.indices {
            if Task.isCancelled { break }
            await runOneJob(at: index, profile: profile)

            // Overall progress message for multi-item.
            if jobs.count > 1 {
                let done = batchCompletedCount + batchFailedCount
                progress = .running(
                    fraction: Double(done) / Double(jobs.count),
                    message: "\(done)/\(jobs.count)"
                )
            }
        }

        if Task.isCancelled {
            progress = .cancelled()
            return
        }

        // Summary
        if jobs.count == 1 {
            // Single-item auto-save already handled inside runOneJob.
            return
        }

        let ok = batchCompletedCount
        let fail = batchFailedCount
        if fail == 0 {
            progress = .succeeded(
                message: String(localized: "Batch complete") + " — \(ok) " + String(localized: "files")
            )
        } else if ok == 0 {
            progress = .failed(
                String(localized: "Batch failed") + " — \(fail) " + String(localized: "errors")
            )
            errorMessage = progress.message
        } else {
            progress = .succeeded(
                message: String(localized: "Batch finished") + " — \(ok) " + String(localized: "ok")
                    + ", \(fail) " + String(localized: "failed")
            )
        }

        // Photos batch: already saved per item. Files batch: results stay in Documents
        // and the results list offers Save All.
    }

    /// Strip-only images use a container we can actually write. RAW/TIFF/GIF
    /// are converted to HEIC and the UI explains why.
    private func outputURL(for profile: EncodingProfile, source: URL) -> URL {
        guard profile.id.isStripOnly,
              MediaImporter.MediaTypeDetector.detect(source) == .image
        else {
            return MediaImporter.outputURL(for: profile, source: source)
        }
        return MediaImporter.outputURL(
            for: profile,
            source: source,
            forcedExtension: MediaImporter.MediaTypeDetector.stripOnlyImageExtension(for: source)
        )
    }

    private func runOneJob(at index: Int, profile: EncodingProfile) async {
        jobs[index].status = .running
        jobs[index].progressFraction = 0
        jobs[index].errorMessage = nil

        let source = jobs[index].sourceURL
        guard FileManager.default.fileExists(atPath: source.path) else {
            jobs[index].status = .failed
            jobs[index].errorMessage = String(localized: "File missing")
            batchFailedCount += 1
            Diagnostics.error("Source file missing", category: .encode, metadata: [
                "ext": source.pathExtension.lowercased(),
            ])
            return
        }

        var profile = profile
        if isBatch, profile.targetFileSizeBytes > 0 {
            // The selected profile carries the first file's duration.
            profile.sourceDurationSeconds = try? await AVURLAsset(url: source).load(.duration).seconds
        }

        let outURL = outputURL(for: profile, source: source)
        let engine = MediaEngineFactory.make(for: profile)
        let engineName = profile.engine.rawValue
        activeEngine = engine

        Diagnostics.info("Encode start", category: .encode, metadata: [
            "profile": profile.id.rawValue,
            "engine": engineName,
            "srcExt": source.pathExtension.lowercased(),
            "outExt": outURL.pathExtension.lowercased(),
            "qualityCRF": profile.qualityCRF.map { "\($0)" } ?? "nil",
            "maxRes": "\(profile.maxResolution)",
            "strip": profile.stripMetadata ? "1" : "0",
            "destination": destination.rawValue,
        ])

        let stream = engine.encode(source: source, destination: outURL, profile: profile)
        var last = EncodingProgress.idle

        for await update in stream {
            if Task.isCancelled {
                engine.cancel()
                break
            }
            last = update

            // Publish at most 100 updates per job: stats arrive several times a
            // second and each publish re-evaluates the whole Form.
            let isTerminal = update.phase != .running
            let stepped = update.fraction - jobs[index].progressFraction >= 0.01
            guard isTerminal || stepped else { continue }

            jobs[index].progressFraction = update.fraction
            // Single-item: mirror into main progress bar.
            if jobs.count == 1 {
                progress = update
            } else {
                // Batch: track the current item, its speed and its file name.
                let name = jobs[index].displayName
                progress = .running(
                    fraction: (Double(batchCompletedCount) + update.fraction) / Double(jobs.count),
                    speed: update.speed,
                    message: update.message.map { "\(name): \($0)" } ?? name
                )
            }
        }

        let phase: EncodingPhase = Task.isCancelled ? .cancelled : last.phase

        switch phase {
        case .cancelled:
            jobs[index].status = .cancelled
            try? FileManager.default.removeItem(at: outURL)
            Diagnostics.info("Encode cancelled", category: .encode, metadata: [
                "profile": profile.id.rawValue,
            ])

        case .failed, .running:
            jobs[index].status = .failed
            jobs[index].errorMessage = last.message ?? "Failed"
            batchFailedCount += 1
            try? FileManager.default.removeItem(at: outURL)
            Diagnostics.encodeEvent(
                profile: profile.id.rawValue,
                engine: engineName,
                success: false,
                detail: last.message,
                sourceExt: source.pathExtension,
                outputExt: outURL.pathExtension,
                inputBytes: jobs[index].sourceBytes
            )
            if jobs.count == 1 {
                Haptics.error()
                errorMessage = jobs[index].errorMessage
                // Full diagnostics report is more useful than a single ffmpeg dump.
                errorLog = Diagnostics.shared.exportReport()
            }

        case .succeeded:
            let finalURL = outURL
            jobs[index].status = .succeeded
            jobs[index].resultURL = finalURL
            jobs[index].progressFraction = 1
            batchCompletedCount += 1

            // Track savings.
            let inputBytes = jobs[index].sourceBytes ?? 0
            let outputBytes = (try? FileManager.default
                .attributesOfItem(atPath: finalURL.path)[.size] as? NSNumber)?.int64Value ?? 0
            jobs[index].resultBytes = outputBytes
            resultBytes = outputBytes
            SavingsTracker.record(inputBytes: inputBytes, outputBytes: outputBytes)
            if let mediaType = jobs[index].mediaType {
                SpotlightIndexer.index(
                    url: finalURL,
                    displayName: finalURL.lastPathComponent,
                    mediaType: mediaType
                )
            }
            totalSavedDisplay = SavingsTracker.savedDisplay
            totalFilesDisplay = SavingsTracker.totalFiles
            totalInputDisplay = Self.inputDisplay(SavingsTracker.totalInputBytes)
            Diagnostics.encodeEvent(
                profile: profile.id.rawValue,
                engine: engineName,
                success: true,
                sourceExt: source.pathExtension,
                outputExt: finalURL.pathExtension,
                inputBytes: inputBytes,
                outputBytes: outputBytes
            )

            if jobs.count == 1 {
                Haptics.success()
                autoSave(url: finalURL)
            } else if saveDestination.prefersPhotos(sourceIsPhotos: sourceType == .photos),
                      Self.photosImportExtensions.contains(finalURL.pathExtension.lowercased()) {
                // The result stays in the results list, so it can still be saved by hand.
                if let message = await photosSaver(finalURL) {
                    jobs[index].errorMessage = message
                    errorMessage = message
                } else {
                    discardResult(finalURL)
                }
            }
        }

        activeEngine = nil
    }

    /// Refresh the ETA whenever the main progress changes. Progress publishes
    /// at ~1% steps, which keeps this cheap.
    private func refreshETA() {
        guard isEncoding, progress.phase == .running,
              let started = encodeStartedAt else { return }
        let elapsed = Date.now.timeIntervalSince(started)
        if let remaining = EncodeETA.remaining(elapsed: elapsed, fraction: progress.fraction) {
            etaSeconds = remaining
        }
    }

    /// One local banner for an encode that finished while the app was away.
    private func postCompletionIfNeeded() {
        guard !isEncoding,
              let message = progress.message,
              progress.phase == .succeeded || progress.phase == .failed else { return }
        EncodeNotifications.postCompletion(message: message)
    }

    // MARK: - Multi-output

    /// Run one source through multiple output formats sequentially.
    private func runMultiOutput() async {
        encodeStartedAt = .now
        beginLifecycle()
        batchCompletedCount = 0
        batchFailedCount = 0
        defer {
            isEncoding = false
            activeEngine = nil
            encodeLifecycle.end(success: !Task.isCancelled)
            encodeTask = nil
        }
        guard let source = jobs.first?.sourceURL else { return }

        for kind in multiOutputKinds {
            if Task.isCancelled { break }

            let p = profile(for: kind)
            let outURL = MediaImporter.outputURL(for: p, source: source)

            progress = .running(fraction: 0, message: "\(kind.displayName)…")

            let engine = MediaEngineFactory.make(for: p)
            activeEngine = engine

            let stream = engine.encode(source: source, destination: outURL, profile: p)
            var last = EncodingProgress.idle

            for await update in stream {
                if Task.isCancelled { engine.cancel(); break }
                last = update
                progress = update
            }

            let phase: EncodingPhase = Task.isCancelled ? .cancelled : last.phase

            if phase == .succeeded {
                batchCompletedCount += 1
                let inputBytes = jobs.first?.sourceBytes ?? 0
                let outputBytes = (try? FileManager.default
                    .attributesOfItem(atPath: outURL.path)[.size] as? NSNumber)?.int64Value ?? 0
                SavingsTracker.record(inputBytes: inputBytes, outputBytes: outputBytes)
                totalSavedDisplay = SavingsTracker.savedDisplay
                totalFilesDisplay = SavingsTracker.totalFiles
                totalInputDisplay = Self.inputDisplay(SavingsTracker.totalInputBytes)

                // Spotlight index.
                if let mediaType = detectedMediaType {
                    SpotlightIndexer.index(
                        url: outURL,
                        displayName: outURL.lastPathComponent,
                        mediaType: mediaType
                    )
                }

                // Keep outputs out of the jobs array so the input queue stays intact.
                let resultJob = BatchJob(
                    sourceURL: source,
                    displayName: "\(kind.displayName) → \(outURL.lastPathComponent)",
                    status: .succeeded,
                    progressFraction: 1,
                    resultURL: outURL,
                    resultBytes: outputBytes
                )
                multiOutputResults.append(resultJob)
            } else if phase == .failed || phase == .running {
                batchFailedCount += 1
            }
            activeEngine = nil
        }

        if Task.isCancelled {
            progress = .cancelled()
        } else if batchFailedCount == 0 {
            Haptics.success()
            progress = .succeeded(
                message: String(localized: "Outputs created") + ": \(batchCompletedCount)"
            )
        } else if batchCompletedCount == 0 {
            Haptics.error()
            progress = .failed(
                String(localized: "Batch failed") + " — \(batchFailedCount) " + String(localized: "errors")
            )
            errorMessage = progress.message
        } else {
            progress = .succeeded(
                message: "\(batchCompletedCount) " + String(localized: "ok")
                    + ", \(batchFailedCount) " + String(localized: "failed")
            )
        }
    }

    func toggleMultiOutput(kind: EncodingProfile.Kind) {
        if multiOutputKinds.contains(kind) {
            multiOutputKinds.removeAll { $0 == kind }
        } else {
            multiOutputKinds.append(kind)
        }
    }

    private static let photosImportExtensions: Set<String> = [
        "mp4", "mov", "m4v", "jpg", "jpeg", "heic", "heif", "png", "gif",
    ]

    private func autoSave(url: URL) {
        let ext = url.pathExtension.lowercased()

        if saveDestination.prefersPhotos(sourceIsPhotos: sourceType == .photos) {
            if Self.photosImportExtensions.contains(ext) {
                saveSingleToPhotos(url)
            } else {
                progress = .succeeded(
                    message: String(localized: "Photos can't import") + " .\(ext) — "
                        + String(localized: "choose where to save")
                )
                pendingExportURL = url
                if jobs.count == 1 { jobs[0].resultURL = url }
            }
        } else {
            progress = .succeeded(message: String(localized: "Choose where to save…"))
            pendingExportURL = url
            if jobs.count == 1 { jobs[0].resultURL = url }
        }
    }

    private func saveSingleToPhotos(_ url: URL) {
        Task {
            if let message = await photosSaver(url) {
                errorMessage = message
                return
            }
            savedToPhotos = true
            progress = .succeeded(message: String(localized: "Saved to Photos ✓"))
            discardResult(url)
        }
    }

    /// Photos holds its own copy, so ours only takes up space.
    private func discardResult(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        SpotlightIndexer.remove(identifier: url.lastPathComponent)
        for i in jobs.indices where jobs[i].resultURL == url {
            jobs[i].resultURL = nil
        }
    }

    /// Copies a file into Photos. Returns a message when that fails.
    private static func addToPhotos(_ url: URL) async -> String? {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("minamise-\(UUID().uuidString.prefix(8)).\(url.pathExtension)")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        do {
            try FileManager.default.copyItem(at: url, to: tempURL)
        } catch {
            return String(localized: "Couldn't stage file for Photos") + ": \(error.localizedDescription)"
        }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return String(localized: "Photos access denied. Allow access in Settings → Privacy.")
        }

        let isVideo = ["mp4", "mov", "m4v"].contains(tempURL.pathExtension.lowercased())
        // Photos reads these from images itself, but not from every MP4.
        let captured = isVideo ? await captureInfo(of: tempURL) : (date: nil, location: nil)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: isVideo ? .video : .photo, fileURL: tempURL, options: nil)
                if let date = captured.date { request.creationDate = date }
                if let location = captured.location { request.location = location }
            }
            return nil
        } catch {
            return String(localized: "Couldn't save to Photos") + ": \(error.localizedDescription)"
        }
    }

    /// When and where a video was filmed, if the file still says so.
    static func captureInfo(of url: URL) async -> (date: Date?, location: CLLocation?) {
        guard let items = try? await AVURLAsset(url: url).load(.metadata) else { return (nil, nil) }
        var date: Date?
        var location: CLLocation?
        for item in items {
            switch item.identifier {
            case .isoUserDataDate, .quickTimeMetadataCreationDate, .quickTimeUserDataCreationDate:
                date = try? await item.load(.dateValue)
            case .identifier3GPUserDataLocation, .quickTimeMetadataLocationISO6709, .quickTimeUserDataLocationISO6709,
                 AVMetadataIdentifier("uiso/loci"):
                location = (try? await item.load(.stringValue)).flatMap(coordinate(iso6709:))
            default:
                break
            }
        }
        return (date, location)
    }

    /// Reads "+13.7563+100.5018/" (ISO 6709 decimal degrees); altitude is ignored.
    static func coordinate(iso6709 text: String) -> CLLocation? {
        guard let match = text.firstMatch(of: /^([+-]\d{1,2}(?:\.\d+)?)([+-]\d{1,3}(?:\.\d+)?)/),
              let latitude = Double(match.1), let longitude = Double(match.2),
              CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
    }

#if DEBUG
    /// Seeds a demo image job for screenshots/UI tests (`-UI_TEST_DEMO_JOB`).
    func seedDemoJobForUITesting() {
        // Screenshots use real files: comma-separated paths on the host Mac.
        if let paths = ProcessInfo.processInfo.environment["UI_TEST_DEMO_FILES"] {
            handleImportedURLs(paths.split(separator: ",").map { URL(fileURLWithPath: String($0)) })
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("demo-\(UUID().uuidString).jpg")
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800))
        let image = renderer.image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
            let text = "Minamise" as NSString
            text.draw(
                at: CGPoint(x: 80, y: 340),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 120, weight: .bold),
                    .foregroundColor: UIColor.white,
                ]
            )
        }
        guard let data = image.jpegData(compressionQuality: 0.9) else { return }
        try? data.write(to: url)
        replaceJobs(with: [BatchJob(sourceURL: url, displayName: "Demo photo.jpg")])
    }
#endif

}
