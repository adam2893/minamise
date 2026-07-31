import Foundation
import Photos
import AVFoundation
import CoreMedia
import UniformTypeIdentifiers

/// Day-0 spike helpers for Library Cleaner (1.1).
///
/// Call from a debug menu or unit/device test to lock APIs before building UI.
/// Not used in production encode paths yet.
enum PhotoLibraryProbe {

    struct ResourceInfo: Sendable, Equatable {
        var resourceTypeRaw: Int
        var uniformTypeIdentifier: String?
        var originalFilename: String?
        /// Best-effort byte size (0 if unknown).
        var fileSize: Int64
    }

    struct AssetSummary: Sendable, Equatable {
        var localIdentifier: String
        var mediaType: Int
        var pixelWidth: Int
        var pixelHeight: Int
        var duration: TimeInterval
        var mediaSubtypesRaw: UInt
        var resources: [ResourceInfo]
        var estimatedBytes: Int64
        var videoCodecHint: String?
    }

    // MARK: - Auth

    static func authorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static func requestReadWriteAccess() async -> PHAuthorizationStatus {
        await withCheckedContinuation { cont in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                cont.resume(returning: status)
            }
        }
    }

    // MARK: - Size / resources

    /// Enumerate `PHAssetResource` rows and best-effort file sizes.
    ///
    /// Apple does not document a public `fileSize` on `PHAssetResource`.
    /// On current iOS, KVC `fileSize` often works; we also accept 0 and let
    /// callers fall back to exporting the file.
    static func resourceInfos(for asset: PHAsset) -> [ResourceInfo] {
        PHAssetResource.assetResources(for: asset).map { res in
            var size: Int64 = 0
            if let n = res.value(forKey: "fileSize") as? CLongLong {
                size = Int64(n)
            } else if let n = res.value(forKey: "fileSize") as? NSNumber {
                size = n.int64Value
            }
            return ResourceInfo(
                resourceTypeRaw: Int(res.type.rawValue),
                uniformTypeIdentifier: res.uniformTypeIdentifier,
                originalFilename: res.originalFilename,
                fileSize: size
            )
        }
    }

    static func estimatedTotalBytes(for asset: PHAsset) -> Int64 {
        // Prefer the largest non-adjustment resource (full photo / video).
        let infos = resourceInfos(for: asset)
        return infos.map(\.fileSize).max() ?? 0
    }

    // MARK: - Fetch sample

    /// Fast metadata pass over up to `limit` recent assets.
    static func summarizeRecentAssets(limit: Int = 50) -> [AssetSummary] {
        let status = authorizationStatus()
        guard status == .authorized || status == .limited else { return [] }

        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.fetchLimit = limit
        let fetch = PHAsset.fetchAssets(with: opts)

        var out: [AssetSummary] = []
        out.reserveCapacity(min(limit, fetch.count))
        fetch.enumerateObjects { asset, _, stop in
            if out.count >= limit {
                stop.pointee = true
                return
            }
            let resources = resourceInfos(for: asset)
            out.append(
                AssetSummary(
                    localIdentifier: asset.localIdentifier,
                    mediaType: Int(asset.mediaType.rawValue),
                    pixelWidth: asset.pixelWidth,
                    pixelHeight: asset.pixelHeight,
                    duration: asset.duration,
                    mediaSubtypesRaw: asset.mediaSubtypes.rawValue,
                    resources: resources,
                    estimatedBytes: resources.map(\.fileSize).max() ?? 0,
                    videoCodecHint: nil
                )
            )
        }
        return out
    }

    // MARK: - Codec probe (video)

    /// Loads an `AVAsset` and returns a short codec hint (e.g. `hvc1`, `avc1`).
    static func videoCodecHint(for asset: PHAsset, networkAccess: Bool) async -> String? {
        guard asset.mediaType == .video else { return nil }

        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = networkAccess
        options.deliveryMode = .mediumQualityFormat
        options.version = .current

        let avAsset: AVAsset? = await withCheckedContinuation { cont in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { asset, _, _ in
                cont.resume(returning: asset)
            }
        }
        guard let avAsset else { return nil }

        guard let track = try? await avAsset.loadTracks(withMediaType: .video).first else {
            return nil
        }
        let descriptions = try? await track.load(.formatDescriptions)
        guard let desc = descriptions?.first else { return nil }

        let type = CMFormatDescriptionGetMediaSubType(desc)
        // FourCC → string
        let chars: [Character] = [
            Character(UnicodeScalar((type >> 24) & 0xff)!),
            Character(UnicodeScalar((type >> 16) & 0xff)!),
            Character(UnicodeScalar((type >> 8) & 0xff)!),
            Character(UnicodeScalar(type & 0xff)!),
        ]
        return String(chars).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Write / delete smoke (optional, destructive)

    /// Creates a new Photos asset from a local video/image file URL.
    static func createAsset(fromFileURL url: URL) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            var placeholderId: String?
            PHPhotoLibrary.shared().performChanges({
                let req: PHAssetChangeRequest?
                let ext = url.pathExtension.lowercased()
                if ["mp4", "mov", "m4v"].contains(ext) {
                    req = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                } else {
                    req = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
                }
                placeholderId = req?.placeholderForCreatedAsset?.localIdentifier
            }, completionHandler: { ok, error in
                if let error {
                    cont.resume(throwing: error)
                } else if ok, let id = placeholderId {
                    cont.resume(returning: id)
                } else {
                    cont.resume(throwing: ProbeError.createFailed)
                }
            })
        }
    }

    enum ProbeError: Error {
        case createFailed
        case notAuthorized
    }
}
