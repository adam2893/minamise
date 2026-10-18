import AppIntents
import Foundation

enum MinamisePreset: String, AppEnum {
    case balanced
    case compatible
    case smallest
    case gif
    case jpeg
    case heic
    case audioM4A
    case audioMP3
    case stripOnly

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Preset")
    }

    static var caseDisplayRepresentations: [MinamisePreset: DisplayRepresentation] {
        [
            .balanced: DisplayRepresentation(title: "Balanced"),
            .compatible: DisplayRepresentation(title: "Max Compatibility"),
            .smallest: DisplayRepresentation(title: "Smallest File"),
            .gif: DisplayRepresentation(title: "Make GIF"),
            .jpeg: DisplayRepresentation(title: "Convert to JPEG"),
            .heic: DisplayRepresentation(title: "Convert to HEIC"),
            .audioM4A: DisplayRepresentation(title: "Extract Audio (M4A)"),
            .audioMP3: DisplayRepresentation(title: "Extract Audio (MP3)"),
            .stripOnly: DisplayRepresentation(title: "Strip Metadata Only"),
        ]
    }
}

enum MinamisePresetResolver {
    static func kind(
        for preset: MinamisePreset,
        mediaType: EncodingProfile.MediaType
    ) throws -> EncodingProfile.Kind {
        switch (preset, mediaType) {
        case (.balanced, .video):      return .highEfficiency
        case (.balanced, .image):      return .convertToHEIC
        case (.balanced, .audio):      return .extractAudioAAC
        case (.compatible, .video):    return .maxCompatibility
        case (.compatible, .image):    return .convertToJPEG
        case (.compatible, .audio):    return .extractAudioAAC
        case (.smallest, .video):      return .highEfficiency
        case (.smallest, .image):      return .convertToHEIC
        case (.smallest, .audio):      return .extractAudioAAC
        case (.gif, .video):           return .convertToGIF
        case (.jpeg, .image):          return .convertToJPEG
        case (.heic, .image):          return .convertToHEIC
        case (.audioM4A, .audio), (.audioM4A, .video): return .extractAudioAAC
        case (.audioMP3, .audio), (.audioMP3, .video): return .extractAudio
        case (.stripOnly, _):          return .stripMetadataOnly
        default:
            throw MinamiseIntentError.unsupportedPreset
        }
    }

    static func profile(
        for preset: MinamisePreset,
        mediaType: EncodingProfile.MediaType,
        stripMetadata: Bool
    ) throws -> EncodingProfile {
        let kind = try kind(for: preset, mediaType: mediaType)
        var profile = EncodingProfile.preset(for: kind)
        let qualityFraction = preset == .smallest ? 0.25 : 0.5
        profile.qualityCRF = kind.crf(for: qualityFraction)
        profile.stripMetadata = stripMetadata || preset == .stripOnly
        return profile
    }
}
