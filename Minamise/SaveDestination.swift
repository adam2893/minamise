import Foundation

/// Where completed results go.
enum SaveDestination: String, CaseIterable, Identifiable, Sendable {
    /// Photos imports save to Photos; Files imports ask where to save.
    case automatic
    case photos
    case files

    static let storageKey = "saveDestination"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .automatic: return String(localized: "Match Source")
        case .photos: return String(localized: "Photos")
        case .files: return String(localized: "Files…")
        }
    }

    var explanation: String {
        switch self {
        case .automatic:
            return String(localized: "Photos imports save to Photos; Files imports ask where to save.")
        case .photos:
            return String(localized: "Save photos and videos to Photos automatically. Originals are untouched. Audio still asks where to save.")
        case .files:
            return String(localized: "Ask where to save each result. Files remembers your last folder.")
        }
    }

    func prefersPhotos(sourceIsPhotos: Bool) -> Bool {
        switch self {
        case .automatic: return sourceIsPhotos
        case .photos: return true
        case .files: return false
        }
    }
}
