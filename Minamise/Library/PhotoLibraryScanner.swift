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

/// PhotoKit pass over metadata, file sizes and video codecs. No frame decode.
enum PhotoLibraryScanner {
    private static let maxConcurrentProbes = 8

    static func scan(settings: LibraryScanSettings) async throws -> LibraryScanResult {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
            throw LibraryScanError.notAuthorized
        }

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeHiddenAssets = false
        options.wantsIncrementalChangeDetails = false
        let fetch = PHAsset.fetchAssets(with: options)

        let candidates = try await withThrowingTaskGroup(of: LibraryCandidate?.self) { group in
            var found: [LibraryCandidate] = []
            for index in 0..<fetch.count {
                try Task.checkCancellation()
                if index >= maxConcurrentProbes, let candidate = try await group.next() ?? nil {
                    found.append(candidate)
                }
                let asset = fetch.object(at: index)
                group.addTask { await candidate(for: asset, settings: settings) }
            }
            for try await candidate in group {
                if let candidate { found.append(candidate) }
            }
            return found
        }
        try Task.checkCancellation()

        let sorted = Array(
            LibraryHeuristics.sorted(candidates, by: settings.sortOrder).prefix(settings.candidateLimit)
        )
        return LibraryScanResult(
            candidates: sorted,
            scannedCount: fetch.count,
            totalBytes: sorted.reduce(0) { $0 + $1.fileSize },
            estimatedSavings: LibraryHeuristics.totalEstimatedSavings(sorted)
        )
    }

    private static func candidate(for asset: PHAsset, settings: LibraryScanSettings) async -> LibraryCandidate? {
        let mediaType: EncodingProfile.MediaType
        switch asset.mediaType {
        case .video: mediaType = .video
        case .image: mediaType = .image
        default: return nil
        }

        let resources = PHAssetResource.assetResources(for: asset)
        let original = resources.first {
            $0.type == .photo || $0.type == .video
                || $0.type == .fullSizePhoto || $0.type == .fullSizeVideo
        }
        let isRAW = resources.contains { resource in
            UTType(resource.uniformTypeIdentifier)?.conforms(to: .rawImage) == true
        }

        func snapshot(bytes: Int64, codec: String?, isInICloud: Bool = false) -> LibraryAssetSnapshot {
            LibraryAssetSnapshot(
                mediaType: mediaType,
                fileSize: bytes,
                duration: asset.mediaType == .video ? asset.duration : nil,
                codecHint: codec,
                uniformTypeIdentifier: original?.uniformTypeIdentifier,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                isRAW: isRAW,
                isLivePhoto: asset.mediaSubtypes.contains(.photoLive),
                isCinematic: asset.mediaSubtypes.contains(.videoCinematic),
                isHighFrameRate: asset.mediaSubtypes.contains(.videoHighFrameRate),
                isTimelapse: asset.mediaSubtypes.contains(.videoTimelapse),
                isInICloud: isInICloud
            )
        }

        // Opening the file is the slow part; skip items no size could qualify.
        guard LibraryHeuristics.isCandidate(snapshot(bytes: .max, codec: nil), settings: settings) else { return nil }

        let measured: LibraryAssetSnapshot
        if let file = await PhotoLibraryProbe.localFile(for: asset) {
            measured = snapshot(bytes: file.bytes, codec: file.codec)
        } else if settings.downloadFromICloud {
            let bytes = LibraryHeuristics.estimatedBytes(
                mediaType: mediaType,
                pixels: asset.pixelWidth * asset.pixelHeight,
                duration: asset.duration,
                uniformTypeIdentifier: original?.uniformTypeIdentifier,
                isRAW: isRAW
            )
            measured = snapshot(bytes: bytes, codec: nil, isInICloud: true)
        } else {
            return nil
        }
        guard LibraryHeuristics.isCandidate(measured, settings: settings) else { return nil }
        return LibraryCandidate(
            assetIdentifier: asset.localIdentifier,
            displayName: original?.originalFilename,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            creationDate: asset.creationDate,
            snapshot: measured
        )
    }
}
