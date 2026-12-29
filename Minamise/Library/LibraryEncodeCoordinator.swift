import AVFoundation
import Foundation
import Observation
import Photos
import UniformTypeIdentifiers

struct LibraryEncodeResult: Identifiable, Sendable {
    let id = UUID()
    let candidate: LibraryCandidate
    let newAssetIdentifier: String?
    let outputBytes: Int64
    let errorMessage: String?
}

enum LibraryEncodeError: LocalizedError, Sendable {
    case assetMissing
    case resourceMissing
    case encodeFailed(String?)
    case notSmaller
    case photosSaveFailed
    case photosDeleteFailed

    var errorDescription: String? {
        switch self {
        case .assetMissing: return String(localized: "The photo could not be found.")
        case .resourceMissing: return String(localized: "No original resource is available for this item.")
        case .encodeFailed(let message): return message ?? String(localized: "Encoding failed.")
        case .notSmaller: return String(localized: "The result wasn't smaller, so the original was kept.")
        case .photosSaveFailed: return String(localized: "The result could not be saved to Photos.")
        case .photosDeleteFailed: return String(localized: "The original could not be deleted.")
        }
    }
}

@MainActor
@Observable
final class LibraryEncodeCoordinator {
    enum State: Equatable {
        case idle
        case running
        case finished
        case cancelled
    }

    var state: State = .idle
    var currentName: String?
    var totalCount = 0
    var currentFraction: Double = 0
    var completedCount = 0
    var failedCount = 0
    var results: [LibraryEncodeResult] = []
    /// Set when the new files were saved but the originals are still there.
    var deleteWarning: String?

    private let lifecycle = EncodeLifecycle()
    private var activeEngine: (any MediaEncoderProtocol)?
    private var cancelled = false

    var isEncoding: Bool { state == .running }
    var processedCount: Int { completedCount + failedCount }

    var overallFraction: Double {
        guard totalCount > 0 else { return 0 }
        return min(1, (Double(processedCount) + currentFraction) / Double(totalCount))
    }

    func start(candidates: [LibraryCandidate], settings: LibraryScanSettings) async {
        guard state != .running, !candidates.isEmpty else { return }

        totalCount = candidates.count
        currentFraction = 0
        completedCount = 0
        failedCount = 0
        results = []
        deleteWarning = nil
        cancelled = false
        state = .running
        lifecycle.begin(name: "Minamise.Library")
        var replacedIdentifiers: [String] = []

        defer {
            lifecycle.end()
            activeEngine = nil
            state = cancelled ? .cancelled : .finished
        }

        for candidate in candidates {
            if cancelled || Task.isCancelled {
                cancelled = true
                break
            }
            currentName = candidate.displayName ?? candidate.mediaType.displayName
            currentFraction = 0

            do {
                let staged = try await stage(candidate, settings: settings)
                defer { try? FileManager.default.removeItem(at: staged) }
                if cancelled || Task.isCancelled { throw CancellationError() }

                let profile = profile(for: candidate)
                let output = MediaImporter.outputURL(for: profile, source: staged)
                defer { try? FileManager.default.removeItem(at: output) }

                let engine = makeEngine(for: profile)
                activeEngine = engine
                let lastEvent = await run(
                    engine: engine,
                    source: staged,
                    destination: output,
                    profile: profile
                )
                activeEngine = nil

                if cancelled || Task.isCancelled || lastEvent?.phase == .cancelled {
                    cancelled = true
                    break
                }
                guard lastEvent?.phase == .succeeded else {
                    throw LibraryEncodeError.encodeFailed(lastEvent?.message)
                }

                let inputBytes = Self.fileSize(staged)
                let outputBytes = Self.fileSize(output)
                try await Self.validate(output: output, against: staged, mediaType: candidate.mediaType)

                let newIdentifier = try await saveToPhotos(
                    url: output,
                    replacing: candidate
                )
                SavingsTracker.record(inputBytes: inputBytes, outputBytes: outputBytes)
                replacedIdentifiers.append(candidate.assetIdentifier)

                results.append(
                    LibraryEncodeResult(
                        candidate: candidate,
                        newAssetIdentifier: newIdentifier,
                        outputBytes: outputBytes,
                        errorMessage: nil
                    )
                )
                completedCount += 1
            } catch is CancellationError {
                cancelled = true
                break
            } catch {
                failedCount += 1
                results.append(
                    LibraryEncodeResult(
                        candidate: candidate,
                        newAssetIdentifier: nil,
                        outputBytes: 0,
                        errorMessage: error.localizedDescription
                    )
                )
            }
        }

        // One request for the whole run: Photos asks the user to confirm each one.
        if settings.deleteOriginalsAfterSaving, !replacedIdentifiers.isEmpty {
            do {
                try await deleteOriginals(identifiers: replacedIdentifiers)
            } catch {
                deleteWarning = String(localized: "Saved, but couldn't delete the original: \(error.localizedDescription)")
            }
        }
    }

    func cancel() {
        cancelled = true
        activeEngine?.cancel()
    }

    /// Balanced Library Cleaner default: hardware HEVC for video, HEIC for photos.
    func profile(for candidate: LibraryCandidate) -> EncodingProfile {
        let kind: EncodingProfile.Kind = candidate.mediaType == .video ? .highEfficiency : .convertToHEIC
        var profile = EncodingProfile.preset(for: kind)
        profile.qualityCRF = kind.crf(for: 0.5)
        profile.stripMetadata = true
        return profile
    }

    // MARK: - Pipeline

    private func stage(_ candidate: LibraryCandidate, settings: LibraryScanSettings) async throws -> URL {
        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: [candidate.assetIdentifier], options: nil)
        guard let asset = fetch.firstObject else { throw LibraryEncodeError.assetMissing }

        let resources = PHAssetResource.assetResources(for: asset)
        guard let resource = Self.preferredTypes(for: candidate.mediaType).lazy
            .compactMap({ type in resources.first { $0.type == type } }).first ?? resources.first
        else {
            throw LibraryEncodeError.resourceMissing
        }

        let ext = UTType(resource.uniformTypeIdentifier)?.preferredFilenameExtension
            ?? (candidate.mediaType == .video ? "mov" : "jpg")
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LibraryCleaner", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let staged = directory.appendingPathComponent("\(UUID().uuidString).\(ext)")

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = settings.downloadFromICloud

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().writeData(
                for: resource,
                toFile: staged,
                options: options
            ) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
        return staged
    }

    /// Full-size resources exist only on edited assets and hold what the user sees,
    /// so they win over the unedited original.
    static func preferredTypes(for mediaType: EncodingProfile.MediaType) -> [PHAssetResourceType] {
        mediaType == .video
            ? [.fullSizeVideo, .video]
            : [.fullSizePhoto, .photo, .alternatePhoto]
    }

    static func fileSize(_ url: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// Last check before a result may replace an original: complete and smaller.
    static func validate(
        output: URL,
        against source: URL,
        mediaType: EncodingProfile.MediaType
    ) async throws {
        let outputBytes = fileSize(output)
        guard outputBytes > 0 else { throw LibraryEncodeError.encodeFailed(nil) }
        guard outputBytes < fileSize(source) else { throw LibraryEncodeError.notSmaller }

        if mediaType == .video {
            let expected = try await videoDuration(source)
            let actual = try await videoDuration(output)
            guard abs(expected - actual) <= 0.5 else { throw LibraryEncodeError.encodeFailed(nil) }
        }
    }

    private static func videoDuration(_ url: URL) async throws -> Double {
        guard let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first else {
            throw LibraryEncodeError.encodeFailed(nil)
        }
        return try await track.load(.timeRange).duration.seconds
    }

    private func makeEngine(for profile: EncodingProfile) -> any MediaEncoderProtocol {
        MediaEngineFactory.make(for: profile)
    }

    private func run(
        engine: any MediaEncoderProtocol,
        source: URL,
        destination: URL,
        profile: EncodingProfile
    ) async -> EncodingProgress? {
        var last: EncodingProgress?
        for await event in engine.encode(source: source, destination: destination, profile: profile) {
            last = event
            currentFraction = event.fraction
            if cancelled || Task.isCancelled {
                engine.cancel()
                break
            }
        }
        return last
    }

    private func saveToPhotos(
        url: URL,
        replacing candidate: LibraryCandidate
    ) async throws -> String? {
        let original = PHAsset.fetchAssets(
            withLocalIdentifiers: [candidate.assetIdentifier],
            options: nil
        ).firstObject
        var placeholder: PHObjectPlaceholder?

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                let request: PHAssetChangeRequest?
                switch candidate.mediaType {
                case .video:
                    request = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                case .image:
                    request = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
                case .audio:
                    request = nil
                }
                // The file's own metadata is stripped; keep its place in the library.
                if let original {
                    request?.creationDate = original.creationDate
                    request?.location = original.location
                    request?.isFavorite = original.isFavorite
                }
                placeholder = request?.placeholderForCreatedAsset
            } completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? LibraryEncodeError.photosSaveFailed)
                }
            }
        }

        return placeholder?.localIdentifier
    }

    private func deleteOriginals(identifiers: [String]) async throws {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        guard assets.count > 0 else { return }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            } completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? LibraryEncodeError.photosDeleteFailed)
                }
            }
        }
    }
}
