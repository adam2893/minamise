import Foundation

/// Destination presets — tuned combinations of codec + quality + resolution
/// for common sharing targets. Users pick a destination; settings auto-fill.
enum Destination: String, CaseIterable, Identifiable, Sendable {
    case general
    case imessage
    case email
    case instagram
    case discord
    case web
    case original

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .general:   return "General"
        case .imessage:  return "iMessage"
        case .email:     return "Email"
        case .instagram: return "Instagram"
        case .discord:   return "Discord"
        case .web:       return "Web / Embed"
        case .original:  return "Keep Resolution"
        }
    }

    var explanation: String {
        switch self {
        case .general:   return "Balanced quality and size for everyday use."
        case .imessage:  return "720p H.264 — small enough to send quickly."
        case .email:     return "480p H.264 — fits most email attachment limits."
        case .instagram: return "1080p H.264 — optimal for Instagram posts."
        case .discord:   return "720p H.264 — stays under Discord's 25 MB limit."
        case .web:       return "720p H.264 with faststart — ready to embed."
        case .original:  return "No resolution change — compress at source size."
        }
    }

    /// Max longest-side resolution in pixels (0 = keep original).
    var maxResolution: Int {
        switch self {
        case .general:   return 0
        case .imessage:   return 720
        case .email:      return 480
        case .instagram:  return 1080
        case .discord:    return 720
        case .web:        return 720
        case .original:   return 0
        }
    }

    /// Suggested quality fraction (0=smallest, 1=best).
    var qualityFraction: Double {
        switch self {
        case .general:   return 0.5
        case .imessage:  return 0.3
        case .email:     return 0.25
        case .instagram: return 0.6
        case .discord:   return 0.35
        case .web:       return 0.4
        case .original:  return 0.5
        }
    }

    /// Suggested profile kind for video.
    var suggestedVideoKind: EncodingProfile.Kind {
        switch self {
        case .general, .instagram, .web: return .highEfficiency
        case .imessage, .email, .discord: return .maxCompatibility
        case .original:                   return .highEfficiency
        }
    }

    /// Whether this destination applies to the given media type.
    func applies(to type: EncodingProfile.MediaType) -> Bool {
        switch self {
        case .general, .original: return true
        case .imessage, .email, .instagram, .discord, .web: return type == .video
        }
    }
}
