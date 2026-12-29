import Foundation

/// User-facing encoding presets. Each preset routes to either `HardwareEncoder`
/// (H.264 / H.265) or `FFmpegEngine` (AV1, images, audio, strip-only).
struct EncodingProfile: Identifiable, Hashable, Sendable {

    enum Engine: String, Sendable {
        case hardware   // AVAssetWriter + VideoToolbox
        case ffmpeg     // ffmpeg-kit / ImageIO
    }

    enum MediaType: String, CaseIterable, Identifiable, Sendable {
        case video
        case image
        case audio

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .video: return String(localized: "Video")
            case .image: return String(localized: "Image")
            case .audio: return String(localized: "Audio")
            }
        }
    }

    enum Kind: String, CaseIterable, Identifiable, Sendable {
        // Video
        case highEfficiency
        case maxCompatibility
        case nextGenWeb
        case convertToGIF

        // Image
        case convertToPNG
        case convertToJPEG
        case convertToHEIC

        // Audio
        case extractAudio       // MP3
        case extractAudioAAC    // M4A/AAC
        case extractAudioWAV    // WAV
        case convertToOGG
        case convertToFLAC
        case convertToMP3

        /// No re-encode: strip EXIF/container metadata only (any media type).
        case stripMetadataOnly

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .highEfficiency:    return String(localized: "High Efficiency")
            case .maxCompatibility:  return String(localized: "Max Compatibility")
            case .nextGenWeb:        return String(localized: "Experimental (AV1)")
            case .convertToGIF:      return String(localized: "Make GIF")
            case .convertToPNG:      return String(localized: "Convert to PNG")
            case .convertToJPEG:     return String(localized: "Convert to JPEG")
            case .convertToHEIC:     return String(localized: "Convert to HEIC")
            case .extractAudio:      return String(localized: "Extract Audio (MP3)")
            case .extractAudioAAC:   return String(localized: "Extract Audio (M4A)")
            case .extractAudioWAV:   return String(localized: "Extract Audio (WAV)")
            case .convertToOGG:      return String(localized: "Convert to OGG (Opus)")
            case .convertToFLAC:     return String(localized: "Convert to FLAC")
            case .convertToMP3:      return String(localized: "Convert to MP3")
            case .stripMetadataOnly: return String(localized: "Strip Metadata Only")
            }
        }

        var explanation: String {
            switch self {
            case .highEfficiency:
                return String(localized: "H.265 / HEVC via Apple VideoToolbox. Best size for modern devices.")
            case .maxCompatibility:
                return String(localized: "H.264 via Apple VideoToolbox. Plays on every device.")
            case .nextGenWeb:
                return String(localized: "AV1 in MP4 via software encoding (libaom). Slow and battery-intensive.")
            case .convertToGIF:
                return String(localized: "High-quality animated GIF (up to 1080p, 256 colours). Best for short clips — files get large quickly.")
            case .convertToPNG:
                return String(localized: "Lossless PNG. Best for screenshots and graphics.")
            case .convertToJPEG:
                return String(localized: "Universal JPEG. Smallest file, great for sharing.")
            case .convertToHEIC:
                return String(localized: "HEIC (HEVC still image). Smaller than JPEG, great quality.")
            case .extractAudio:
                return String(localized: "Strip video, keep audio as MP3.")
            case .extractAudioAAC:
                return String(localized: "Strip video, keep audio as AAC in M4A. Apple-native, smaller than MP3.")
            case .extractAudioWAV:
                return String(localized: "Strip video, keep audio as uncompressed WAV. Perfect quality, large file.")
            case .convertToOGG:
                return String(localized: "Opus in OGG container.")
            case .convertToFLAC:
                return String(localized: "Lossless FLAC. Perfect quality, larger file.")
            case .convertToMP3:
                return String(localized: "Universal MP3.")
            case .stripMetadataOnly:
                return String(localized: "Remove location, EXIF, and container tags. Video and audio are copied without re-encoding; photos are rewritten (RAW, TIFF and GIF become HEIC).")
            }
        }

        /// Primary media family. `stripMetadataOnly` is universal (see `isUniversal`).
        var mediaType: MediaType {
            switch self {
            case .highEfficiency, .maxCompatibility, .nextGenWeb, .convertToGIF: return .video
            case .convertToPNG, .convertToJPEG, .convertToHEIC:   return .image
            case .extractAudio, .extractAudioAAC, .extractAudioWAV,
                 .convertToOGG, .convertToFLAC, .convertToMP3: return .audio
            case .stripMetadataOnly: return .video // unused when isUniversal
            }
        }

        /// Shown for every detected media type (and mixed batches).
        var isUniversal: Bool { self == .stripMetadataOnly }

        var hasQualitySlider: Bool {
            crfRange.lowerBound != crfRange.upperBound
        }

        /// Whether this preset re-encodes media (false = stream-copy / pixel rewrite only).
        var isStripOnly: Bool { self == .stripMetadataOnly }

        /// Whether this preset supports trim (start/end) before encoding.
        var supportsTrim: Bool {
            switch self {
            case .highEfficiency, .maxCompatibility, .nextGenWeb, .convertToGIF:
                return true
            case .extractAudio, .extractAudioAAC, .extractAudioWAV,
                 .convertToOGG, .convertToFLAC, .convertToMP3:
                return true
            default:
                return false
            }
        }

        /// Whether this preset supports target-file-size mode.
        /// GIF ignores it (the palette filter graph has no bitrate mode).
        var supportsTargetSize: Bool {
            switch self {
            case .highEfficiency, .maxCompatibility, .nextGenWeb:
                return true
            default:
                return false
            }
        }
    }

    let id: Kind
    let engine: Engine
    /// Output extension, or `"*"` to keep the source extension (strip-only).
    let outputExtension: String

    var qualityCRF: Int?
    var stripMetadata: Bool = false
    /// Max output resolution on the shorter side (720 = 720p). 0 = keep original.
    var maxResolution: Int = 0
    /// Trim: start time in seconds (0 = from beginning).
    var trimStart: Double = 0
    /// Trim: end time in seconds (0 = to end).
    var trimEnd: Double = 0
    /// Target output file size in bytes (0 = no target, use CRF/quality).
    var targetFileSizeBytes: Int64 = 0

    /// Duration of the source, when known. Used for target-size bitrate maths.
    var sourceDurationSeconds: Double?

    /// Whether trim is active (both bounds set and non-zero).
    var isTrimmed: Bool {
        trimStart > 0 || trimEnd > 0
    }

    /// Trim end must be after trim start (0 means "to the end").
    var hasValidTrim: Bool {
        trimEnd == 0 || trimEnd > trimStart
    }

    /// Seconds of media that will be encoded, or nil when the length is unknown.
    func encodedDuration(of sourceDuration: Double?) -> Double? {
        let end = trimEnd > 0 ? trimEnd : (sourceDuration ?? 0)
        return end > 0 ? max(0.1, end - trimStart) : nil
    }

    static let presets: [EncodingProfile] = [
        .init(id: .highEfficiency,    engine: .hardware, outputExtension: "mp4"),
        .init(id: .maxCompatibility, engine: .hardware, outputExtension: "mp4"),
        .init(id: .nextGenWeb,        engine: .ffmpeg,   outputExtension: "mp4"),
        .init(id: .convertToGIF,      engine: .ffmpeg,   outputExtension: "gif"),
        .init(id: .convertToPNG,      engine: .ffmpeg,   outputExtension: "png"),
        .init(id: .convertToJPEG,     engine: .ffmpeg,   outputExtension: "jpg"),
        .init(id: .convertToHEIC,     engine: .ffmpeg,   outputExtension: "heic"),
        .init(id: .extractAudio,      engine: .ffmpeg,   outputExtension: "mp3"),
        .init(id: .extractAudioAAC,   engine: .ffmpeg,   outputExtension: "m4a"),
        .init(id: .extractAudioWAV,   engine: .ffmpeg,   outputExtension: "wav"),
        .init(id: .convertToOGG,      engine: .ffmpeg,   outputExtension: "ogg"),
        .init(id: .convertToFLAC,     engine: .ffmpeg,   outputExtension: "flac"),
        .init(id: .convertToMP3,      engine: .ffmpeg,   outputExtension: "mp3"),
        .init(id: .stripMetadataOnly, engine: .ffmpeg,   outputExtension: "*"),
    ]

    static func preset(for kind: Kind) -> EncodingProfile {
        presets.first { $0.id == kind } ?? presets[0]
    }
}

// MARK: - Quality helpers

extension EncodingProfile.Kind {
    static func label(for fraction: Double) -> String {
        switch fraction {
        case ..<0.33: return String(localized: "Smallest File")
        case 0.33..<0.66: return String(localized: "Balanced")
        default: return String(localized: "Highest Quality")
        }
    }

    func crf(for fraction: Double) -> Int {
        let range = crfRange
        let clamped = max(0, min(1, fraction))
        // Most codecs: higher CRF = worse quality → Smallest maps to upperBound.
        // GIF palette: higher max_colors = better quality → Best maps to upperBound.
        if self == .convertToGIF {
            return range.lowerBound + Int(Double(range.upperBound - range.lowerBound) * clamped)
        }
        return range.upperBound - Int(Double(range.upperBound - range.lowerBound) * clamped)
    }

    var crfRange: ClosedRange<Int> {
        switch self {
        case .highEfficiency, .maxCompatibility: return 0...51
        case .nextGenWeb:                        return 0...63
        // GIF: palette colour count. Smallest=32, Best=256 (see crf(for:)).
        case .convertToGIF:                      return 32...256
        case .convertToJPEG:                     return 1...31
        case .convertToPNG:                      return 0...0
        case .convertToHEIC:                     return 0...100
        case .extractAudio, .extractAudioAAC, .extractAudioWAV: return 0...0
        case .convertToOGG:                      return 0...10
        case .convertToFLAC:                     return 0...12
        case .convertToMP3:                      return 0...9
        case .stripMetadataOnly:                 return 0...0
        }
    }
}
