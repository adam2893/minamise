import Foundation

enum LibrarySortOrder: String, Codable, CaseIterable, Sendable {
    case largest
    case oldest
    case newest
}

/// User-facing scan filters for the Library Cleaner. Persist with UserDefaults later.
struct LibraryScanSettings: Codable, Equatable, Sendable {
    var includeVideos = true
    var includePhotos = true
    var minVideoSizeMB = 50
    var minPhotoSizeMB = 3
    var includeScreenshots = true
    var includeRAW = false
    var includeLivePhotos = false
    var downloadFromICloud = false
    var maxCandidates = 100
    var sortOrder: LibrarySortOrder = .largest
    var deleteOriginalsAfterSaving = false

    var minVideoBytes: Int64 {
        Int64(max(0, minVideoSizeMB)) * 1_000_000
    }

    var minPhotoBytes: Int64 {
        Int64(max(0, minPhotoSizeMB)) * 1_000_000
    }

    var candidateLimit: Int {
        max(1, maxCandidates)
    }
}
