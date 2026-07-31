import Foundation
import SwiftUI
import UIKit
import PhotosUI
import Photos
@preconcurrency import AVFoundation

/// View-model for single-file and batch minamise / strip-metadata jobs.
@MainActor
final class MinamiseViewModel: ObservableObject {

    enum SourceType: Sendable { case files; case photos }

    // MARK: Published — selection & settings

    @Published var jobs: [BatchJob] = []
    @Published var sourceType: SourceType = .files
    @Published var profileKind: EncodingProfile.Kind = .highEfficiency
    @Published var qualityFraction: Double = 0.5
    @Published var stripMetadata: Bool = false
    @Published var progress: EncodingProgress = .idle
    @Published var isEncoding = false
    @Published var errorMessage: String?
    @Published var errorLog: String?
    @Published var pendingExportURL: URL?
    @Published var savedToPhotos = false
    @Published var sizeEstimate: MediaImporter.SizeEstimate?
    @Published var batchCompletedCount = 0
    @Published var batchFailedCount = 0
    @Published var destination: Destination = .general
    @Published var totalSavedDisplay: String = SavingsTracker.savedDisplay
    @Published var totalFilesDisplay: Int = SavingsTracker.totalFiles
    @Published var trimStart: Double = 0
    @Published var trimEnd: Double = 0
    @Published var targetFileSizeMB: Double = 0  // 0 = no target
    @Published var savedBatchPresets: [BatchPreset] = []
    @Published var multiOutputKinds: [EncodingProfile.Kind] = []  // empty = single output

    /// Single-item Photos picker (also used when max selection is 1).
    @Published var photosItem: PhotosPickerItem? {
        didSet {
            guard let item = photosItem else { return }
            handlePhotosItems([item])
        }
    }

    /// Multi Photos selection.
    @Published var photosItems: [PhotosPickerItem] = [] {
        didSet {
            guard !photosItems.isEmpty else { return }
            handlePhotosItems(photosItems)
        }
    }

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

    /// Single type if all jobs agree; nil if mixed/empty.
    var detectedMediaType: EncodingProfile.MediaType? {
        let types = Set(jobs.compactMap(\.mediaType))
        return types.count == 1 ? types.first : nil
    }

    var selectedProfile: EncodingProfile {
        var p = EncodingProfile.preset(for: profileKind)
        p.qualityCRF = profileKind.crf(for: qualityFraction)
        p.stripMetadata = profileKind.isStripOnly ? true : stripMetadata
        p.maxResolution = destination.maxResolution
        p.trimStart = trimStart
        p.trimEnd = trimEnd
        p.targetFileSizeBytes = targetFileSizeMB > 0 ? Int64(targetFileSizeMB * 1_000_000) : 0
        return p
    }

    var canStart: Bool {
        !jobs.isEmpty && !isEncoding && jobs.allSatisfy {
            FileManager.default.fileExists(atPath: $0.sourceURL.path)
        }
    }

    var batchProgressLabel: String {
        guard isEncoding || batchCompletedCount + batchFailedCount > 0 else { return "" }
        let done = batchCompletedCount + batchFailedCount
        return "\(done) of \(jobs.count)"
    }

    // MARK: Private

    private var encodeTask: Task<Void, Never>?
    private var activeEngine: (any MediaEncoderProtocol)?
    private let encodeLifecycle = EncodeLifecycle()
    @Published var durationSeconds: Double?

    init() {
        MediaImporter.cleanupStaleFiles()
        SharedImport.cleanupInbox()
        loadBatchPresets()
    }

    // MARK: - Batch presets

    struct BatchPreset: Codable, Identifiable, Equatable {
        var id: UUID = UUID()
        var name: String
        var profileKind: String
        var qualityFraction: Double
        var destination: String
        var stripMetadata: Bool
    }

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
            consumePendingSharedImportIfNeeded()
        }
    }

    func consumePendingSharedImportIfNeeded() {
        guard let pending = SharedImport.consumePending() else { return }
        do {
            let ext = pending.url.pathExtension.lowercased()
            let looksLikePhotoLibrary =
                ["mov", "mp4", "m4v", "heic", "heif", "jpg", "jpeg", "png", "dng", "tif", "tiff"]
                .contains(ext)
            sourceType = looksLikePhotoLibrary ? .photos : .files
            let staged = try MediaImporter.stage(pending.url)
            try? FileManager.default.removeItem(at: pending.url)
            replaceJobs(with: [BatchJob(sourceURL: staged, displayName: pending.displayName)])
            progress = .running(fraction: 0, message: "Shared file ready")
            Task {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                if progress.message == "Shared file ready" { progress = .idle }
            }
        } catch {
            errorMessage = "Couldn't import shared file: \(error.localizedDescription)"
            try? FileManager.default.removeItem(at: pending.url)
        }
    }

    // MARK: - Import

    func handleImportedURL(_ url: URL) {
        handleImportedURLs([url])
    }

    func handleImportedURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        sourceType = .files
        errorMessage = nil
        var stagedJobs: [BatchJob] = []
        for url in urls {
            do {
                let staged = try MediaImporter.stage(url)
                stagedJobs.append(BatchJob(sourceURL: staged, displayName: url.lastPathComponent))
            } catch {
                errorMessage = "Couldn't import \(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
        if !stagedJobs.isEmpty {
            replaceJobs(with: stagedJobs)
        }
    }

    func handleImporterError(_ error: Error) {
        if (error as NSError).code != NSUserCancelledError {
            errorMessage = error.localizedDescription
        }
    }

    func removeJob(id: UUID) {
        guard !isEncoding else { return }
        jobs.removeAll { $0.id == id }
        syncDerivedFromJobs()
    }

    func clearJobs() {
        guard !isEncoding else { return }
        replaceJobs(with: [])
    }

    private func handlePhotosItems(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        sourceType = .photos
        errorMessage = nil
        progress = .running(fraction: 0, message: "Loading from Photos…")
        Task {
            var staged: [BatchJob] = []
            for item in items {
                if let url = await MediaImporter.persistPhotosPickerItem(item),
                   FileManager.default.fileExists(atPath: url.path) {
                    staged.append(BatchJob(sourceURL: url))
                }
            }
            if staged.isEmpty {
                errorMessage = "Couldn't load from Photos. Try Files, or fewer items."
                progress = .idle
            } else {
                replaceJobs(with: staged)
                progress = .idle
            }
            photosItems = []
            photosItem = nil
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
            if let url = jobs.first?.sourceURL,
               url.lastPathComponent.lowercased().contains("screenshot") {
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
        if jobs.isEmpty {
            durationSeconds = nil
            sizeEstimate = nil
        }
    }

    private func resultReset() {
        errorMessage = nil
        errorLog = nil
        pendingExportURL = nil
        savedToPhotos = false
        batchCompletedCount = 0
        batchFailedCount = 0
        progress = .idle
        for i in jobs.indices {
            jobs[i].status = .pending
            jobs[i].progressFraction = 0
            jobs[i].resultURL = nil
            jobs[i].errorMessage = nil
        }
    }

    private func loadDurationForFirstJob() {
        durationSeconds = nil
        guard let url = jobs.first?.sourceURL else { return }
        Task {
            let asset = AVURLAsset(url: url)
            do {
                let dur = try await asset.load(.duration)
                if dur.isValid, dur.value != 0 {
                    let secs = CMTimeGetSeconds(dur)
                    if secs.isFinite, secs > 0 { durationSeconds = secs }
                }
            } catch {}
            recalculateEstimate()
        }
    }

    // MARK: - Estimate

    func recalculateEstimate() {
        guard let bytes = sourceBytes, bytes > 0 else {
            sizeEstimate = nil
            return
        }
        sizeEstimate = MediaImporter.estimateSize(
            currentBytes: bytes,
            currentURL: sourceURL,
            profile: selectedProfile,
            durationSeconds: durationSeconds
        )
    }

    // MARK: - Encoding (single + batch)

    func startEncoding() {
        guard canStart else { return }
        resultReset()
        Haptics.start()
        if multiOutputKinds.isEmpty {
            encodeTask = Task { [weak self] in
                await self?.runBatch()
            }
        } else {
            encodeTask = Task { [weak self] in
                await self?.runMultiOutput()
            }
        }
    }

    func cancelEncoding() {
        activeEngine?.cancel()
        encodeTask?.cancel()
        encodeTask = nil
        isEncoding = false
        progress = .cancelled()
        encodeLifecycle.end()
        for i in jobs.indices where jobs[i].status == .pending || jobs[i].status == .running {
            jobs[i].status = .cancelled
        }
    }

    private func runBatch() async {
        isEncoding = true
        encodeLifecycle.begin()
        batchCompletedCount = 0
        batchFailedCount = 0
        defer {
            isEncoding = false
            activeEngine = nil
            encodeLifecycle.end()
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
                    message: "Batch \(done)/\(jobs.count)"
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
            progress = .succeeded(message: "Batch complete — \(ok) file\(ok == 1 ? "" : "s")")
        } else if ok == 0 {
            progress = .failed("Batch failed — \(fail) error\(fail == 1 ? "" : "s")")
            errorMessage = progress.message
        } else {
            progress = .succeeded(message: "Batch finished — \(ok) ok, \(fail) failed")
        }

        // Photos batch: already saved per item. Files batch: results stay in Documents.
        if sourceType == .files {
            // Point exporter at first success for convenience.
            if let first = jobs.first(where: { $0.status == .succeeded })?.resultURL {
                pendingExportURL = first
            }
        }
    }

    private func runOneJob(at index: Int, profile: EncodingProfile) async {
        jobs[index].status = .running
        jobs[index].progressFraction = 0
        jobs[index].errorMessage = nil

        let source = jobs[index].sourceURL
        guard FileManager.default.fileExists(atPath: source.path) else {
            jobs[index].status = .failed
            jobs[index].errorMessage = "File missing"
            batchFailedCount += 1
            Diagnostics.error("Source file missing", category: .encode, metadata: [
                "ext": source.pathExtension.lowercased(),
            ])
            return
        }

        let outURL = MediaImporter.outputURL(for: profile, source: source)
        let engine: any MediaEncoderProtocol
        let engineName: String
        if let hw = HardwareEncoder.encoder(for: profile) {
            engine = hw
            engineName = "hardware"
        } else {
            engine = FFmpegEngine(codecID: profile.id.rawValue)
            engineName = "ffmpeg"
        }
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
            jobs[index].progressFraction = update.fraction
            // Single-item: mirror into main progress bar.
            if jobs.count == 1 {
                progress = update
            } else if update.message != nil {
                progress = .running(
                    fraction: (Double(batchCompletedCount) + update.fraction) / Double(jobs.count),
                    message: "\(jobs[index].displayName): \(update.message ?? "")"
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
            SavingsTracker.record(inputBytes: inputBytes, outputBytes: outputBytes)
            totalSavedDisplay = SavingsTracker.savedDisplay
            totalFilesDisplay = SavingsTracker.totalFiles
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
            } else if sourceType == .photos {
                saveToPhotosLibrary(finalURL, updateMainProgress: false)
            }
        }

        activeEngine = nil
    }

    // MARK: - Multi-output

    /// Run one source through multiple output formats sequentially.
    private func runMultiOutput() async {
        guard let source = jobs.first?.sourceURL else { return }
        isEncoding = true
        encodeLifecycle.begin()
        batchCompletedCount = 0
        batchFailedCount = 0
        defer {
            isEncoding = false
            activeEngine = nil
            encodeLifecycle.end()
            encodeTask = nil
        }

        for kind in multiOutputKinds {
            if Task.isCancelled { break }

            var p = EncodingProfile.preset(for: kind)
            p.qualityCRF = kind.crf(for: qualityFraction)
            p.stripMetadata = stripMetadata
            p.maxResolution = destination.maxResolution
            p.trimStart = trimStart
            p.trimEnd = trimEnd

            let outURL = MediaImporter.outputURL(for: p, source: source)

            progress = .running(fraction: 0, message: "Encoding \(kind.displayName)…")

            let engine: any MediaEncoderProtocol
            if let hw = HardwareEncoder.encoder(for: p) {
                engine = hw
            } else {
                engine = FFmpegEngine(codecID: kind.rawValue)
            }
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

                // Spotlight index.
                if let mediaType = detectedMediaType {
                    SpotlightIndexer.index(
                        url: outURL,
                        displayName: outURL.lastPathComponent,
                        mediaType: mediaType
                    )
                }

                // Add as a new job result for the results list.
                let resultJob = BatchJob(
                    sourceURL: source,
                    displayName: "\(kind.displayName) → \(outURL.lastPathComponent)",
                    status: .succeeded,
                    progressFraction: 1,
                    resultURL: outURL
                )
                jobs.append(resultJob)
            } else if phase == .failed || phase == .running {
                batchFailedCount += 1
            }
            activeEngine = nil
        }

        if Task.isCancelled {
            progress = .cancelled()
        } else if batchFailedCount == 0 {
            Haptics.success()
            progress = .succeeded(message: "\(batchCompletedCount) outputs created")
        } else {
            progress = .succeeded(message: "\(batchCompletedCount) ok, \(batchFailedCount) failed")
        }
    }

    func toggleMultiOutput(kind: EncodingProfile.Kind) {
        if multiOutputKinds.contains(kind) {
            multiOutputKinds.removeAll { $0 == kind }
        } else {
            multiOutputKinds.append(kind)
        }
    }

    private func autoSave(url: URL) {
        let ext = url.pathExtension.lowercased()
        let photosCanImport = ["mp4", "mov", "m4v", "jpg", "jpeg", "heic", "heif", "png", "gif"]

        switch sourceType {
        case .photos:
            if photosCanImport.contains(ext) {
                saveToPhotosLibrary(url, updateMainProgress: true)
            } else {
                progress = .succeeded(message: "Photos can't import .\(ext) — choose where to save")
                pendingExportURL = url
                if jobs.count == 1 { jobs[0].resultURL = url }
            }
        case .files:
            progress = .succeeded(message: "Choose where to save…")
            pendingExportURL = url
            if jobs.count == 1 { jobs[0].resultURL = url }
        }
    }

    private func saveToPhotosLibrary(_ url: URL, updateMainProgress: Bool) {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("minamise-\(UUID().uuidString.prefix(8)).\(url.pathExtension)")
        do {
            if FileManager.default.fileExists(atPath: tempURL.path) {
                try FileManager.default.removeItem(at: tempURL)
            }
            try FileManager.default.copyItem(at: url, to: tempURL)
        } catch {
            if updateMainProgress {
                errorMessage = "Couldn't stage file for Photos: \(error.localizedDescription)"
            }
            return
        }

        Task { [weak self] in
            guard let self else { return }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                try? FileManager.default.removeItem(at: tempURL)
                if updateMainProgress {
                    self.errorMessage = "Photos access denied. Allow access in Settings → Privacy."
                }
                return
            }

            let isVideo = ["mp4", "mov", "m4v"].contains(tempURL.pathExtension.lowercased())
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    if isVideo {
                        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: tempURL)
                    } else {
                        PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: tempURL)
                    }
                }
                try? FileManager.default.removeItem(at: tempURL)
                if updateMainProgress {
                    self.savedToPhotos = true
                    self.progress = .succeeded(message: "Saved to Photos ✓")
                    try? FileManager.default.removeItem(at: url)
                    if self.jobs.count == 1 { self.jobs[0].resultURL = nil }
                }
            } catch {
                try? FileManager.default.removeItem(at: tempURL)
                if updateMainProgress {
                    self.errorMessage = "Couldn't save to Photos: \(error.localizedDescription)"
                }
            }
        }
    }
}
