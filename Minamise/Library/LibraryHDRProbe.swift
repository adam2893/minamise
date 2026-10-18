import AVFoundation
import Photos

/// Finds HDR videos among a Library selection before the Cleaner re-encodes
/// them to SDR. Only local videos are inspected; iCloud-only assets are skipped
/// rather than triggering a download just to show a warning.
enum LibraryHDRProbe {
    static func hdrCandidates(in candidates: [LibraryCandidate]) async -> [LibraryCandidate] {
        var matches: [LibraryCandidate] = []

        for candidate in candidates where candidate.mediaType == .video {
            let assets = PHAsset.fetchAssets(
                withLocalIdentifiers: [candidate.assetIdentifier],
                options: nil
            )
            guard let asset = assets.firstObject else { continue }

            let video: AVAsset? = await withCheckedContinuation { continuation in
                let options = PHVideoRequestOptions()
                options.isNetworkAccessAllowed = false
                PHImageManager.default().requestAVAsset(
                    forVideo: asset,
                    options: options
                ) { asset, _, _ in
                    continuation.resume(returning: asset)
                }
            }

            guard let video,
                  let track = try? await video.loadTracks(withMediaType: .video).first,
                  let formats = try? await track.load(.formatDescriptions),
                  HDRDetector.kind(for: formats) != nil else { continue }
            matches.append(candidate)
        }

        return matches
    }
}
