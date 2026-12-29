import Foundation
import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
import CoreTransferable

/// Bridges SwiftUI's file pickers (both `.fileImporter` and `.photosPicker`)
/// to the rest of the app, which expects regular file URLs.
///
/// iOS sandbox pitfall: security-scoped URLs from `.fileImporter` MUST be
/// copied out of the scope before passing to FFmpeg. We stage everything
/// into the app's Documents directory immediately.
enum MediaImporter {

    /// The file types the user can pick for video/audio/image.
    static let allowedContentTypes: [UTType] = [
        .movie, .video, .audio, .image,
    ]

    /// The `PHPickerFilter` matching for the Photos picker.
    static let photosFilter: PHPickerFilter = .any(of: [.videos, .images, .livePhotos])

    // MARK: - Files app importer

    /// Copy a security-scoped URL into Documents, releasing the scope on return.
    /// Copies on a background executor — large videos must not block the UI.
    @discardableResult
    static func stage(_ source: URL) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            try stageSynchronously(source)
        }.value
    }

    private static func stageSynchronously(_ source: URL) throws -> URL {
        let didStart = source.startAccessingSecurityScopedResource()
        defer {
            if didStart { source.stopAccessingSecurityScopedResource() }
        }

        let docs = URL.documentsDirectory
        let ext = source.pathExtension.isEmpty ? "bin" : source.pathExtension
        let stagedURL = docs.appendingPathComponent("input-\(UUID().uuidString).\(ext)")

        if FileManager.default.fileExists(atPath: stagedURL.path) {
            try FileManager.default.removeItem(at: stagedURL)
        }
        try FileManager.default.copyItem(at: source, to: stagedURL)
        return stagedURL
    }

    // MARK: - Photos picker importer

    /// Load a `PhotosPickerItem` into Documents via **file representation**
    /// (not `Data.self`), so large videos are not fully buffered in RAM.
    /// Falls back to `Data` only for small still images when file transfer fails.
    @MainActor
    static func persistPhotosPickerItem(_ item: PhotosPickerItem) async -> PhotosStagedFile? {
        // 1) Preferred: FileRepresentation (movie / image / generic data).
        if let staged = try? await item.loadTransferable(type: PhotosStagedFile.self) {
            return staged
        }

        // 2) Fallback: Data — acceptable for stills; may fail for large videos.
        guard let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty else {
            return nil
        }

        let docs = URL.documentsDirectory

        let ext: String
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            ext = "mov"
        } else if item.supportedContentTypes.contains(where: { $0.conforms(to: .image) }) {
            ext = "heic"
        } else if item.supportedContentTypes.contains(where: { $0.conforms(to: .audio) }) {
            ext = "m4a"
        } else {
            ext = "bin"
        }

        let url = docs.appendingPathComponent("photos-\(UUID().uuidString).\(ext)")
        do {
            try data.write(to: url, options: .atomic)
            return PhotosStagedFile(url: url, name: url.lastPathComponent)
        } catch {
            return nil
        }
    }

    // MARK: - Output URL builder

    static func outputURL(
        for profile: EncodingProfile,
        source: URL? = nil,
        forcedExtension: String? = nil
    ) -> URL {
        let docs = URL.documentsDirectory
        let baseName = "minamised-\(UUID().uuidString.prefix(8))"
        let ext: String
        if let forcedExtension, !forcedExtension.isEmpty {
            ext = forcedExtension
        } else if profile.outputExtension == "*", let source {
            ext = source.pathExtension.isEmpty ? "bin" : source.pathExtension
        } else if profile.outputExtension == "*" {
            ext = "bin"
        } else {
            ext = profile.outputExtension
        }
        return docs.appendingPathComponent("\(baseName).\(ext)")
    }

    /// Pure media-type detection from path extension + UTType (shared with batch jobs / tests).
    enum MediaTypeDetector {
        /// RAW camera containers (Apple ProRAW included).
        static let rawExtensions: Set<String> = [
            "dng", "raw", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2", "pef", "srw",
            "nrw", "kdc", "dcr", "erf", "mrw", "rwl", "srf", "sr2",
        ]

        static func isRAW(_ url: URL) -> Bool {
            rawExtensions.contains(url.pathExtension.lowercased())
        }

        /// Concrete output extension for a metadata-only image rewrite.
        /// RAW and containers ImageIO can't write are converted to HEIC.
        static func stripOnlyImageExtension(for url: URL) -> String {
            switch url.pathExtension.lowercased() {
            case "png": return "png"
            case "jpg", "jpeg": return "jpg"
            case "heic", "heif": return "heic"
            default: return "heic"
            }
        }

        static func detect(_ url: URL) -> EncodingProfile.MediaType? {
            let ext = url.pathExtension.lowercased()
            let videoExts: Set<String> = [
                "mov", "mp4", "m4v", "avi", "mkv", "3gp", "webm", "mts", "m2ts", "ts",
            ]
            let audioExts: Set<String> = [
                "mp3", "wav", "aac", "m4a", "flac", "ogg", "opus", "wma", "aiff", "aif", "caf",
            ]
            // Includes Apple ProRAW (.dng) and common camera RAW containers.
            let imageExts = rawExtensions.union([
                "jpg", "jpeg", "png", "heic", "heif", "webp", "bmp", "gif", "tiff", "tif",
            ])
            if videoExts.contains(ext) { return .video }
            if audioExts.contains(ext) { return .audio }
            if imageExts.contains(ext) { return .image }

            // Fallback: system type database (covers odd extensions / no extension).
            if !ext.isEmpty, let ut = UTType(filenameExtension: ext) {
                if ut.conforms(to: .movie) || ut.conforms(to: .video) { return .video }
                if ut.conforms(to: .audio) { return .audio }
                if ut.conforms(to: .image) || ut.conforms(to: .rawImage) { return .image }
            }
            return nil
        }
    }

    // MARK: - Free space

    /// Bytes iOS can make available for something the user asked for.
    static func availableBytes() -> Int64? {
        try? URL.documentsDirectory
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    /// Nil when `needed` fits with room to spare. Unknown free space counts as enough.
    static func spaceError(needed: Int64, available: Int64?) -> String? {
        let reserve: Int64 = 100_000_000
        guard let available, available < needed + reserve else { return nil }
        let missing = ByteCountFormatter.string(
            fromByteCount: max(1_000_000, needed + reserve - available),
            countStyle: .file
        )
        return String(localized: "Not enough free space. Free up about \(missing) and try again.")
    }

    // MARK: - Cleanup

    /// Deletes the app's own copy of an imported file, never anything else.
    static func discardStagedInput(_ url: URL) {
        let name = url.lastPathComponent
        guard url.deletingLastPathComponent().standardizedFileURL == URL.documentsDirectory.standardizedFileURL,
              name.hasPrefix("input-") || name.hasPrefix("photos-")
        else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Remove old staged input files and output files from Documents.
    /// Called on app launch to prevent the sandbox from growing unbounded.
    static func cleanupStaleFiles() {
        let docs = URL.documentsDirectory

        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: docs,
            includingPropertiesForKeys: [.addedToDirectoryDateKey]
        ) else { return }

        // Staged inputs can go after an hour; results stay a week so the user has
        // time to share them after a relaunch.
        let inputCutoff = Date.now.addingTimeInterval(-3600)
        let outputCutoff = Date.now.addingTimeInterval(-7 * 86_400)
        for url in entries {
            let name = url.lastPathComponent
            let isOutput = name.hasPrefix("minamised-")
            guard isOutput || name.hasPrefix("input-") || name.hasPrefix("photos-") else { continue }
            // Not creationDate: copies keep the original's, so a fresh import of an
            // old file would look stale.
            guard let date = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate
            else { continue }
            if date < (isOutput ? outputCutoff : inputCutoff) {
                try? FileManager.default.removeItem(at: url)
                SpotlightIndexer.remove(identifier: name)
            }
        }
    }

    // MARK: - File size estimation (heuristic)

    /// Rough estimate of the output file size based on input properties and
    /// the target profile. Used only for the "estimated saving" display.
    struct SizeEstimate {
        let currentBytes: Int64
        let estimatedBytes: Int64
        let savingsPercent: Int  // negative when the output is larger

        var savedBytes: Int64 { currentBytes - estimatedBytes }
        var savingsDisplay: String {
            if savingsPercent > 0 {
                return "~\(savingsPercent)% " + String(localized: "smaller")
                    + " (\(ByteCountFormatter.string(fromByteCount: savedBytes, countStyle: .file)))"
            } else if savingsPercent < -100 {
                return String(localized: "Several times larger than the source")
            } else if savingsPercent < 0 {
                return "~\(-savingsPercent)% " + String(localized: "larger")
            } else {
                return String(localized: "Similar size")
            }
        }
    }

    static func estimateSize(
        currentBytes: Int64,
        currentURL: URL?,
        profile: EncodingProfile,
        durationSeconds: Double?,
        sourcePixelSize: CGSize? = nil,
        sourceFrameRate: Double? = nil
    ) -> SizeEstimate? {
        guard currentBytes > 0 else { return nil }

        // GIF is frame-by-frame palette data, so it usually grows instead of shrinking.
        if profile.id == .convertToGIF {
            return gifSizeEstimate(
                currentBytes: currentBytes,
                profile: profile,
                durationSeconds: durationSeconds,
                sourcePixelSize: sourcePixelSize
            )
        }

        // Hardware encodes hit a known bitrate, so use the encoder's own maths.
        if profile.engine == .hardware,
           let sourcePixelSize, sourcePixelSize.width > 0,
           let durationSeconds, durationSeconds > 0,
           let encoded = profile.encodedDuration(of: durationSeconds) {
            let audioBitrate = 128_000
            let videoBitrate = HardwareEncoder.videoBitrate(
                for: profile,
                sourceSize: sourcePixelSize,
                frameRate: sourceFrameRate ?? 30,
                sourceBitrate: Double(currentBytes) * 8 / durationSeconds,
                sourceDuration: durationSeconds,
                audioBitrate: audioBitrate
            )
            let bytes = Double(videoBitrate + audioBitrate) * encoded / 8
            return SizeEstimate(
                currentBytes: currentBytes,
                estimatedBytes: max(Int64(bytes), 1024),
                savingsPercent: Int((1 - bytes / Double(currentBytes)) * 100)
            )
        }

        let ratio: Double
        switch profile.id {
        case .highEfficiency:    ratio = 0.50
        case .maxCompatibility:  ratio = 0.90
        case .nextGenWeb:        ratio = 0.35
        case .convertToGIF:      ratio = 0.20  // handled above
        case .convertToJPEG:     ratio = 0.15
        case .convertToPNG:      ratio = 1.20
        case .convertToHEIC:     ratio = 0.50
        case .extractAudio:      ratio = 0.25
        case .extractAudioAAC:   ratio = 0.20
        case .extractAudioWAV:   ratio = 3.0
        case .convertToOGG:      ratio = 0.70
        case .convertToFLAC:     ratio = 5.0
        case .convertToMP3:      ratio = 0.90
        case .stripMetadataOnly: ratio = 0.98
        }

        var adjusted = ratio
        if let crf = profile.qualityCRF {
            let range = profile.id.crfRange
            if range.upperBound > range.lowerBound {
                let crfFraction = Double(crf - range.lowerBound)
                    / Double(range.upperBound - range.lowerBound)
                let qualityFactor = 1.5 - crfFraction * 1.0
                adjusted = ratio * qualityFactor
            }
        }

        let estimated = Int64(Double(currentBytes) * adjusted)
        let pct = Int((1.0 - adjusted) * 100)

        return SizeEstimate(
            currentBytes: currentBytes,
            estimatedBytes: max(estimated, 1024),
            savingsPercent: pct
        )
    }

    /// Rough GIF size: 20 fps, 256-colour dithered LZW, ~0.4 bytes per pixel per frame.
    /// Deliberately conservative; GIF output depends heavily on motion and dithering.
    private static func gifSizeEstimate(
        currentBytes: Int64,
        profile: EncodingProfile,
        durationSeconds: Double?,
        sourcePixelSize: CGSize?
    ) -> SizeEstimate? {
        guard let duration = profile.encodedDuration(of: durationSeconds) else { return nil }

        let requested = profile.maxResolution > 0 ? profile.maxResolution : 1080
        let cap = Double(max(720, min(1920, requested)))
        let outputWidth = min(cap, sourcePixelSize.map { max(1, Double($0.width)) } ?? cap)
        let aspect: Double
        if let sourcePixelSize, sourcePixelSize.width > 0, sourcePixelSize.height > 0 {
            aspect = Double(sourcePixelSize.width / sourcePixelSize.height)
        } else {
            aspect = 16.0 / 9.0
        }
        let outputHeight = outputWidth / max(aspect, 0.1)
        let frames = duration * 20
        let bytesPerFrame = outputWidth * outputHeight * 0.40
        let estimated = Int64(max(1_048_576, bytesPerFrame * frames))
        let percent = Int((1.0 - Double(estimated) / Double(currentBytes)) * 100)

        return SizeEstimate(
            currentBytes: currentBytes,
            estimatedBytes: estimated,
            savingsPercent: percent
        )
    }

    // MARK: - Private helpers

    /// Stage a received transfer file into Documents with a stable prefix.
    fileprivate static func stageReceivedFile(_ received: URL, preferredExtension: String?) throws -> URL {
        let docs = URL.documentsDirectory
        let ext: String
        if let preferredExtension, !preferredExtension.isEmpty {
            ext = preferredExtension
        } else if !received.pathExtension.isEmpty {
            ext = received.pathExtension
        } else {
            ext = "bin"
        }
        let dest = docs.appendingPathComponent("photos-\(UUID().uuidString).\(ext)")
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try FileManager.default.copyItem(at: received, to: dest)
        return dest
    }
}

// MARK: - File-based Photos Transferable

/// Stages Photos picker content via `FileRepresentation` so large videos
/// stream to disk instead of loading entirely into memory as `Data`.
struct PhotosStagedFile: Transferable {
    let url: URL
    /// Name Photos gave the file, for display.
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        // Movies / videos (primary failure mode for Data.self).
        FileRepresentation(contentType: .movie) { file in
            SentTransferredFile(file.url)
        } importing: { received in
            let dest = try MediaImporter.stageReceivedFile(received.file, preferredExtension: "mov")
            return PhotosStagedFile(url: dest, name: received.file.lastPathComponent)
        }

        FileRepresentation(contentType: .video) { file in
            SentTransferredFile(file.url)
        } importing: { received in
            let dest = try MediaImporter.stageReceivedFile(received.file, preferredExtension: "mp4")
            return PhotosStagedFile(url: dest, name: received.file.lastPathComponent)
        }

        // Still images (HEIC/JPEG/PNG).
        FileRepresentation(contentType: .image) { file in
            SentTransferredFile(file.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "heic" : received.file.pathExtension
            let dest = try MediaImporter.stageReceivedFile(received.file, preferredExtension: ext)
            return PhotosStagedFile(url: dest, name: received.file.lastPathComponent)
        }

        // Generic audiovisual / data fallback (Live Photos stills, odd containers).
        FileRepresentation(contentType: .data) { file in
            SentTransferredFile(file.url)
        } importing: { received in
            let dest = try MediaImporter.stageReceivedFile(received.file, preferredExtension: nil)
            return PhotosStagedFile(url: dest, name: received.file.lastPathComponent)
        }
    }
}
