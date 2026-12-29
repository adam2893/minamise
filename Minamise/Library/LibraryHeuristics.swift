import Foundation

/// Pure scan rules. No PhotoKit, no I/O, fully unit-testable.
enum LibraryHeuristics {
    static let minimumVideoDuration: Double = 3
    static let longVideoDuration: Double = 60
    static let longVideoMinimumBytes: Int64 = 25_000_000
    static let efficientHEVCBitrate: Double = 3_000_000
    static let h264BitrateThreshold: Double = 2_000_000

    static func isCandidate(_ snapshot: LibraryAssetSnapshot, settings: LibraryScanSettings) -> Bool {
        switch snapshot.mediaType {
        case .video:
            return isVideoCandidate(snapshot, settings: settings)
        case .image:
            return isPhotoCandidate(snapshot, settings: settings)
        case .audio:
            return false
        }
    }

    static func isVideoCandidate(_ snapshot: LibraryAssetSnapshot, settings: LibraryScanSettings) -> Bool {
        guard settings.includeVideos, snapshot.fileSize > 0 else { return false }
        guard let duration = snapshot.duration, duration >= minimumVideoDuration else { return false }
        guard !snapshot.isCinematic, !snapshot.isHighFrameRate, !snapshot.isTimelapse else {
            return false
        }

        let bitrate = Double(snapshot.fileSize) * 8 / duration
        if isHEVC(snapshot.codecHint), bitrate < efficientHEVCBitrate {
            return false
        }
        if snapshot.fileSize >= settings.minVideoBytes {
            return true
        }
        if duration >= longVideoDuration, snapshot.fileSize >= longVideoMinimumBytes {
            return true
        }
        if isH264(snapshot.codecHint), bitrate >= h264BitrateThreshold {
            return true
        }
        return false
    }

    static func isPhotoCandidate(_ snapshot: LibraryAssetSnapshot, settings: LibraryScanSettings) -> Bool {
        guard settings.includePhotos, snapshot.fileSize > 0 else { return false }
        if snapshot.isRAW, !settings.includeRAW { return false }
        if snapshot.isLivePhoto, !settings.includeLivePhotos { return false }
        if snapshot.isScreenshot, !settings.includeScreenshots { return false }
        return snapshot.fileSize >= settings.minPhotoBytes
    }

    /// Typical size of an item we can't read because it is only in iCloud. Photos has
    /// no public API for the real size.
    static func estimatedBytes(
        mediaType: EncodingProfile.MediaType,
        pixels: Int,
        duration: Double,
        uniformTypeIdentifier: String?,
        isRAW: Bool
    ) -> Int64 {
        switch mediaType {
        case .video:
            // About 60 MB a minute at 1080p and 170 MB at 4K, as iPhones record HEVC.
            return Int64(duration * 1_000_000 * pow(Double(pixels) / (1920 * 1080), 0.75))
        case .image:
            let type = uniformTypeIdentifier?.lowercased() ?? ""
            let bytesPerPixel = isRAW ? 2 : type.contains("hei") ? 0.15 : type.contains("png") ? 1 : 0.35
            return Int64(Double(pixels) * bytesPerPixel)
        case .audio:
            return 0
        }
    }

    static func sorted(_ candidates: [LibraryCandidate], by order: LibrarySortOrder) -> [LibraryCandidate] {
        switch order {
        case .largest:
            return candidates.sorted { $0.fileSize > $1.fileSize }
        case .oldest:
            return candidates.sorted {
                ($0.creationDate ?? .distantFuture) < ($1.creationDate ?? .distantFuture)
            }
        case .newest:
            return candidates.sorted {
                ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast)
            }
        }
    }

    static func totalEstimatedSavings(_ candidates: [LibraryCandidate]) -> ClosedRange<Int64> {
        let lower = candidates.reduce(Int64(0)) { $0 + $1.estimatedSavedBytes.lowerBound }
        let upper = candidates.reduce(Int64(0)) { $0 + $1.estimatedSavedBytes.upperBound }
        return lower...max(lower, upper)
    }

    private static func isHEVC(_ codec: String?) -> Bool {
        guard let codec = codec?.lowercased() else { return false }
        return codec.hasPrefix("hvc") || codec.hasPrefix("hev") || codec.contains("hevc")
    }

    private static func isH264(_ codec: String?) -> Bool {
        guard let codec = codec?.lowercased() else { return false }
        return codec.hasPrefix("avc") || codec.contains("h264")
    }
}
