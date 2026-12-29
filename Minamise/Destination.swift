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
        case .general:   return String(localized: "General")
        case .imessage:  return String(localized: "iMessage")
        case .email:     return String(localized: "Email")
        case .instagram: return String(localized: "Instagram")
        case .discord:   return String(localized: "Discord")
        case .web:       return String(localized: "Web / Embed")
        case .original:  return String(localized: "Keep Resolution")
        }
    }

    var explanation: String {
        switch self {
        case .general:   return String(localized: "Balanced quality and size for everyday use.")
        case .imessage:  return String(localized: "720p H.264 — small enough to send quickly.")
        case .email:     return String(localized: "480p H.264 — fits most email attachment limits.")
        case .instagram: return String(localized: "1080p H.264 — optimal for Instagram posts.")
        case .discord:   return String(localized: "720p H.264 — stays under Discord's 20 MB limit.")
        case .web:       return String(localized: "720p H.264 with faststart — ready to embed.")
        case .original:  return String(localized: "No resolution change — compress at source size.")
        }
    }

    /// Max resolution on the shorter side: 720 = 720p (0 = keep original).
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

    /// Target size in MB for services with an upload limit (0 = none).
    var targetFileSizeMB: Double { self == .discord ? 20 : 0 }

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
        case .general, .original: return .highEfficiency
        case .imessage, .email, .instagram, .discord, .web: return .maxCompatibility
        }
    }

}
