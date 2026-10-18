import Foundation
import Photos
import UniformTypeIdentifiers

struct LibraryScanResult: Sendable {
    let candidates: [LibraryCandidate]
    let scannedCount: Int
    let totalBytes: Int64
    let estimatedSavings: ClosedRange<Int64>
}

enum LibraryScanError: Error, Sendable {
    case notAuthorized
}

/// Fast PhotoKit pass: metadata and resource sizes only, no frame decode.
enum PhotoLibraryScanner {
    static func scan(settings: LibraryScanSettings) async throws -> LibraryScanResult {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
            throw LibraryScanError.notAuthorized
        }
        return try await Task.detached(priority: .userInitiated) {
            try scanSynchronously(settings: settings)
        }.value
    }

    private static func scanSynchronously(settings: LibraryScanSettings) throws -> LibraryScanResult {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeHiddenAssets = false
        options.wantsIncrementalChangeDetails = false

        let fetch = PHAsset.fetchAssets(with: options)
        var candidates: [LibraryCandidate] = []
        var scanned = 0

        fetch.enumerateObjects { asset, _, stop in
            if Task.isCancelled {
                stop.pointee = true
                return
            }
            scanned += 1

            let mediaType: EncodingProfile.MediaType?
            switch asset.mediaType {
            case .video: mediaType = .video
            case .image: mediaType = .image
            default: mediaType = nil
            }
            guard let mediaType else { return }

            let resources = PHAssetResource.assetResources(for: asset)
            let original = resources.first {
                $0.type == .photo || $0.type == .video
                    || $0.type == .fullSizePhoto || $0.type == .fullSizeVideo
            }

            let isRAW = resources.contains { resource in
                guard let type = UTType(resource.uniformTypeIdentifier) else { return false }
                return type.conforms(to: .rawImage)
            }

            // TODO(1.1): confirm a review-safe PHAssetResource size path before shipping;
            // the current probe uses KVC and must not be the only production source.
            let snapshot = LibraryAssetSnapshot(
                mediaType: mediaType,
                fileSize: PhotoLibraryProbe.estimatedTotalBytes(for: asset),
                duration: asset.mediaType == .video ? asset.duration : nil,
                codecHint: nil,
                uniformTypeIdentifier: original?.uniformTypeIdentifier,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                isRAW: isRAW,
                isLivePhoto: asset.mediaSubtypes.contains(.photoLive),
                isCinematic: asset.mediaSubtypes.contains(.videoCinematic),
                isHighFrameRate: asset.mediaSubtypes.contains(.videoHighFrameRate),
                isTimelapse: asset.mediaSubtypes.contains(.videoTimelapse)
            )

            guard LibraryHeuristics.isCandidate(snapshot, settings: settings) else { return }
            candidates.append(
                LibraryCandidate(
                    assetIdentifier: asset.localIdentifier,
                    displayName: original?.originalFilename,
                    pixelWidth: asset.pixelWidth,
                    pixelHeight: asset.pixelHeight,
                    creationDate: asset.creationDate,
                    snapshot: snapshot
                )
            )
        }

        if Task.isCancelled { throw CancellationError() }

        var sorted = LibraryHeuristics.sorted(candidates, by: settings.sortOrder)
        if sorted.count > settings.candidateLimit {
            sorted = Array(sorted.prefix(settings.candidateLimit))
        }

        return LibraryScanResult(
            candidates: sorted,
            scannedCount: scanned,
            totalBytes: sorted.reduce(0) { $0 + $1.fileSize },
            estimatedSavings: LibraryHeuristics.totalEstimatedSavings(sorted)
        )
    }
}
