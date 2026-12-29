import AVFoundation
import CoreMedia
import Photos

/// Size and codec of an asset's current version, read from its local file.
/// iCloud-only assets return nil: scanning must not trigger downloads.
enum PhotoLibraryProbe {
    struct LocalFile: Sendable, Equatable {
        var bytes: Int64
        var codec: String?
    }

    static func localFile(for asset: PHAsset) async -> LocalFile? {
        switch asset.mediaType {
        case .video: return await localVideo(for: asset)
        case .image: return await localImage(for: asset)
        default: return nil
        }
    }

    private static func localVideo(for asset: PHAsset) async -> LocalFile? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat

        let video: AVAsset? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                continuation.resume(returning: video)
            }
        }
        guard let file = video as? AVURLAsset, let bytes = fileSize(file.url) else { return nil }

        let track = try? await file.loadTracks(withMediaType: .video).first
        let format = try? await track?.load(.formatDescriptions).first
        return LocalFile(bytes: bytes, codec: format.map { fourCC(CMFormatDescriptionGetMediaSubType($0)) })
    }

    private static func localImage(for asset: PHAsset) async -> LocalFile? {
        let options = PHContentEditingInputRequestOptions()
        options.isNetworkAccessAllowed = false
        // Declining the adjustments returns the edited photo, not the original.
        options.canHandleAdjustmentData = { _ in false }

        let url: URL? = await withCheckedContinuation { continuation in
            asset.requestContentEditingInput(with: options) { input, _ in
                continuation.resume(returning: input?.fullSizeImageURL)
            }
        }
        return url.flatMap(fileSize).map { LocalFile(bytes: $0) }
    }

    private static func fileSize(_ url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
    }

    /// "hvc1", "avc1" and so on.
    static func fourCC(_ code: FourCharCode) -> String {
        String(decoding: [24, 16, 8, 0].map { UInt8((code >> $0) & 0xff) }, as: UTF8.self)
    }
}
