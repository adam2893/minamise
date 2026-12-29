import Foundation

/// One Photos asset the Library Cleaner may minamise.
struct LibraryCandidate: Identifiable, Equatable, Sendable {
    let assetIdentifier: String
    let mediaType: EncodingProfile.MediaType
    let displayName: String?
    let fileSize: Int64
    let pixelWidth: Int
    let pixelHeight: Int
    let duration: Double?
    let codecHint: String?
    let uniformTypeIdentifier: String?
    let creationDate: Date?
    let isScreenshot: Bool
    let isRAW: Bool
    let isLivePhoto: Bool
    /// Only in iCloud, so `fileSize` is an estimate and the codec is unknown.
    let isInICloud: Bool

    var id: String { assetIdentifier }
    var isVideo: Bool { mediaType == .video }
    var isImage: Bool { mediaType == .image }

    init(
        assetIdentifier: String,
        displayName: String?,
        pixelWidth: Int,
        pixelHeight: Int,
        creationDate: Date?,
        snapshot: LibraryAssetSnapshot
    ) {
        self.assetIdentifier = assetIdentifier
        self.mediaType = snapshot.mediaType
        self.displayName = displayName
        self.fileSize = snapshot.fileSize
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = snapshot.duration
        self.codecHint = snapshot.codecHint
        self.uniformTypeIdentifier = snapshot.uniformTypeIdentifier
        self.creationDate = creationDate
        self.isScreenshot = snapshot.isScreenshot
        self.isRAW = snapshot.isRAW
        self.isLivePhoto = snapshot.isLivePhoto
        self.isInICloud = snapshot.isInICloud
    }

    /// Fraction of the current file size expected to be saved, as a range.
    var estimatedSavingsFraction: ClosedRange<Double> {
        switch mediaType {
        case .video:
            if isInICloud { return 0.0...0.55 }
            return isAlreadyHEVC ? 0.0...0.10 : 0.25...0.55
        case .image:
            if isRAW { return 0.20...0.50 }
            if isAlreadyHEIC { return 0.0...0.10 }
            return 0.30...0.50
        case .audio:
            return 0.0...0.0
        }
    }

    var estimatedSavedBytes: ClosedRange<Int64> {
        let lower = Int64(Double(fileSize) * estimatedSavingsFraction.lowerBound)
        let upper = Int64(Double(fileSize) * estimatedSavingsFraction.upperBound)
        return lower...max(lower, upper)
    }

    var bitrateBitsPerSecond: Double? {
        guard let duration, duration > 0, fileSize > 0 else { return nil }
        return Double(fileSize) * 8 / duration
    }

    private var codec: String {
        codecHint?.lowercased() ?? ""
    }

    var isAlreadyHEVC: Bool {
        codec.hasPrefix("hvc") || codec.hasPrefix("hev") || codec.contains("hevc")
    }

    private var isAlreadyHEIC: Bool {
        guard let uti = uniformTypeIdentifier?.lowercased() else { return false }
        return uti.contains("heic") || uti.contains("heif")
    }
}

/// Pure, PhotoKit-free view of the asset fields the heuristics need.
struct LibraryAssetSnapshot: Equatable, Sendable {
    let mediaType: EncodingProfile.MediaType
    let fileSize: Int64
    let duration: Double?
    let codecHint: String?
    let uniformTypeIdentifier: String?
    let isScreenshot: Bool
    let isRAW: Bool
    let isLivePhoto: Bool
    let isCinematic: Bool
    let isHighFrameRate: Bool
    let isTimelapse: Bool
    let isInICloud: Bool

    init(
        mediaType: EncodingProfile.MediaType,
        fileSize: Int64,
        duration: Double? = nil,
        codecHint: String? = nil,
        uniformTypeIdentifier: String? = nil,
        isScreenshot: Bool = false,
        isRAW: Bool = false,
        isLivePhoto: Bool = false,
        isCinematic: Bool = false,
        isHighFrameRate: Bool = false,
        isTimelapse: Bool = false,
        isInICloud: Bool = false
    ) {
        self.mediaType = mediaType
        self.fileSize = fileSize
        self.duration = duration
        self.codecHint = codecHint
        self.uniformTypeIdentifier = uniformTypeIdentifier
        self.isScreenshot = isScreenshot
        self.isRAW = isRAW
        self.isLivePhoto = isLivePhoto
        self.isCinematic = isCinematic
        self.isHighFrameRate = isHighFrameRate
        self.isTimelapse = isTimelapse
        self.isInICloud = isInICloud
    }
}
