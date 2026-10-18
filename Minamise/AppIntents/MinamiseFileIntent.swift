import AppIntents
import Foundation
import UniformTypeIdentifiers

struct MinamiseFileIntent: AppIntent {
    static var title: LocalizedStringResource = "Minamise File"
    static var description = IntentDescription("Minamise a media file on-device.")
    static var openAppWhenRun = false

    static var parameterSummary: some ParameterSummary {
        Summary("Minamise \(\.$file) using \(\.$preset)") {
            \.$stripMetadata
        }
    }

    @Parameter(
        title: "File",
        supportedContentTypes: [.movie, .video, .audio, .image]
    )
    var file: IntentFile

    @Parameter(title: "Preset")
    var preset: MinamisePreset

    @Parameter(title: "Strip Metadata")
    var stripMetadata: Bool

    @Parameter(title: "Trim Start")
    var trimStart: Double?

    @Parameter(title: "Trim End")
    var trimEnd: Double?

    init() {
        preset = .balanced
        stripMetadata = false
        trimStart = nil
        trimEnd = nil
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let source = try await stagedSource()
        defer { try? FileManager.default.removeItem(at: source) }
        let mediaType = try detectedMediaType(for: source)
        let profile = try resolvedProfile(for: mediaType)

        if !profile.id.isStripOnly,
           mediaType == .video,
           let hdr = await HDRDetector.kind(forMediaAt: source) {
            let note = String(
                format: String(localized: "HDR source (%@). Re-encoding flattens it to SDR. Choose Strip Metadata Only to preserve HDR."),
                hdr.displayName
            )
            try await requestConfirmation(
                actionName: .continue,
                dialog: IntentDialog(stringLiteral: note)
            )
        }

        let output = try await encode(source: source, mediaType: mediaType, profile: profile)
        let base = URL(fileURLWithPath: file.filename)
            .deletingPathExtension()
            .lastPathComponent
        let safeBase = base.isEmpty ? "minamised" : base
        let outputName = "\(safeBase)-minamised.\(output.pathExtension)"
        let outputType = UTType(filenameExtension: output.pathExtension)
        var result = IntentFile(fileURL: output, filename: outputName, type: outputType)
        result.removedOnCompletion = false
        return .result(value: result)
    }

    /// Encodes the input and returns the output URL. Exposed for tests.
    func encode() async throws -> URL {
        let source = try await stagedSource()
        defer { try? FileManager.default.removeItem(at: source) }
        let mediaType = try detectedMediaType(for: source)
        let profile = try resolvedProfile(for: mediaType)
        return try await encode(source: source, mediaType: mediaType, profile: profile)
    }

    /// Preset, strip, and trim resolved to an engine profile.
    private func resolvedProfile(for mediaType: EncodingProfile.MediaType) throws -> EncodingProfile {
        var profile = try MinamisePresetResolver.profile(
            for: preset,
            mediaType: mediaType,
            stripMetadata: stripMetadata
        )

        let start = max(0, trimStart ?? 0)
        let end = max(0, trimEnd ?? 0)
        if end > 0, end <= start {
            throw MinamiseIntentError.invalidTrim
        }
        profile.trimStart = start
        profile.trimEnd = end
        return profile
    }

    private func encode(
        source: URL,
        mediaType: EncodingProfile.MediaType,
        profile: EncodingProfile
    ) async throws -> URL {
        let forcedExtension: String? = {
            guard profile.id == .stripMetadataOnly, mediaType == .image else { return nil }
            return MediaImporter.MediaTypeDetector.stripOnlyImageExtension(for: source)
        }()

        let output = MediaImporter.outputURL(
            for: profile,
            source: source,
            forcedExtension: forcedExtension
        )

        let engine = MediaEngineFactory.make(for: profile)
        var finalEvent: EncodingProgress?
        for await event in engine.encode(source: source, destination: output, profile: profile) {
            finalEvent = event
            if Task.isCancelled {
                engine.cancel()
                throw CancellationError()
            }
            if event.phase == .failed {
                throw MinamiseIntentError.encodingFailed(event.message)
            }
            if event.phase == .cancelled {
                throw CancellationError()
            }
        }

        guard finalEvent?.phase == .succeeded else {
            throw MinamiseIntentError.encodingFailed(finalEvent?.message)
        }

        let fileSize = try output.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard fileSize > 0 else {
            throw MinamiseIntentError.emptyOutput
        }
        return output
    }

    private func stagedSource() async throws -> URL {
        if let url = file.fileURL {
            do {
                return try await MediaImporter.stage(url)
            } catch {
                throw MinamiseIntentError.unreadableFile
            }
        }

        let data = file.data
        guard !data.isEmpty else { throw MinamiseIntentError.unreadableFile }

        let ext = URL(fileURLWithPath: file.filename).pathExtension
        let safeExt = ext.isEmpty ? (file.type?.preferredFilenameExtension ?? "bin") : ext
        let destination = URL.documentsDirectory
            .appendingPathComponent("intent-\(UUID().uuidString).\(safeExt)")

        do {
            try data.write(to: destination, options: .atomic)
        } catch {
            throw MinamiseIntentError.unreadableFile
        }
        return destination
    }

    private func detectedMediaType(for source: URL) throws -> EncodingProfile.MediaType {
        if let declared = file.type {
            if declared.conforms(to: .movie) || declared.conforms(to: .video) { return .video }
            if declared.conforms(to: .image) || declared.conforms(to: .rawImage) { return .image }
            if declared.conforms(to: .audio) { return .audio }
        }
        if let detected = MediaImporter.MediaTypeDetector.detect(source) {
            return detected
        }
        throw MinamiseIntentError.unsupportedFileType
    }
}

enum MinamiseIntentError: LocalizedError {
    case unsupportedFileType
    case unsupportedPreset
    case unreadableFile
    case emptyOutput
    case invalidTrim
    case encodingFailed(String?)

    var errorDescription: String? {
        switch self {
        case .unsupportedFileType:
            return String(localized: "This file type isn't supported.")
        case .unsupportedPreset:
            return String(localized: "This preset doesn't support that file type.")
        case .unreadableFile:
            return String(localized: "The file could not be read.")
        case .emptyOutput:
            return String(localized: "The encoded file is empty.")
        case .invalidTrim:
            return String(localized: "Trim end must be after trim start.")
        case .encodingFailed(let message):
            return message ?? String(localized: "Encoding failed.")
        }
    }
}
