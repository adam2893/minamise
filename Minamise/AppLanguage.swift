import Foundation

/// In-app language override for every shipped localization.
///
/// The selection writes `AppleLanguages` in this app's preferences domain —
/// the same key iOS uses for Settings → Apps → Minamise → Language — so the
/// in-app picker and the system per-app language stay consistent. Foundation
/// caches the bundle localization, so a change applies on the next launch.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system = ""
    case english = "en"
    case german = "de"
    case italian = "it"
    case spanish = "es-ES"
    case turkish = "tr"
    case french = "fr-FR"
    case indonesian = "id"
    case japanese = "ja"
    case korean = "ko"
    case portuguese = "pt-BR"
    case thai = "th"
    case russian = "ru"
    case simplifiedChinese = "zh-Hans"

    static let storageKey = "appLanguage"
    static let appleLanguagesKey = "AppleLanguages"

    var id: String { rawValue.isEmpty ? "system" : rawValue }

    var isSystem: Bool { self == .system }

    /// Language name in its own language, matching the system language picker.
    var endonym: String {
        switch self {
        case .system: return String(localized: "System (device)")
        case .english: return "English"
        case .german: return "Deutsch"
        case .italian: return "Italiano"
        case .spanish: return "Español"
        case .turkish: return "Türkçe"
        case .french: return "Français"
        case .indonesian: return "Bahasa Indonesia"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .portuguese: return "Português (Brasil)"
        case .thai: return "ไทย"
        case .russian: return "Русский"
        case .simplifiedChinese: return "简体中文"
        }
    }

    /// The language picked in-app, or `.system` when there is no override.
    static func stored(in defaults: UserDefaults = .standard) -> AppLanguage {
        guard let raw = defaults.string(forKey: storageKey),
              let language = AppLanguage(rawValue: raw) else { return .system }
        return language
    }

    /// Persist the choice and point the next launch at it.
    func apply(to defaults: UserDefaults = .standard) {
        if isSystem {
            defaults.removeObject(forKey: Self.storageKey)
            defaults.removeObject(forKey: Self.appleLanguagesKey)
        } else {
            defaults.set(rawValue, forKey: Self.storageKey)
            defaults.set([rawValue], forKey: Self.appleLanguagesKey)
        }
    }
}
