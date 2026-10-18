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
    case photosSaveFailed
    case photosDeleteFailed

    var errorDescription: String? {
        switch self {
        case .assetMissing: return String(localized: "The photo could not be found.")
        case .resourceMissing: return String(localized: "No original resource is available for this item.")
        case .encodeFailed(let message): return message ?? String(localized: "Encoding failed.")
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
        cancelled = false
        state = .running

        defer {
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

                let newIdentifier = try await saveToPhotos(
                    url: output,
                    mediaType: candidate.mediaType
                )
                let outputBytes = (try? FileManager.default
                    .attributesOfItem(atPath: output.path)[.size] as? NSNumber)?.int64Value ?? 0
                SavingsTracker.record(inputBytes: candidate.fileSize, outputBytes: outputBytes)

                var warning: String?
                if settings.deleteOriginalsAfterSaving {
                    do {
                        try await deleteOriginal(identifier: candidate.assetIdentifier)
                    } catch {
                        warning = String(localized: "Saved, but couldn't delete the original: \(error.localizedDescription)")
                    }
                }

                results.append(
                    LibraryEncodeResult(
                        candidate: candidate,
                        newAssetIdentifier: newIdentifier,
                        outputBytes: outputBytes,
                        errorMessage: warning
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
        let preferred: [PHAssetResourceType] = candidate.mediaType == .video
            ? [.video, .fullSizeVideo]
            : [.photo, .fullSizePhoto, .alternatePhoto]
        guard let resource = resources.first(where: { preferred.contains($0.type) }) ?? resources.first else {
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

    private func makeEngine(for profile: EncodingProfile) -> any MediaEncoderProtocol {
        if let hardware = HardwareEncoder.encoder(for: profile) {
            return hardware
        }
        return FFmpegEngine(codecID: profile.id.rawValue)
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
        mediaType: EncodingProfile.MediaType
    ) async throws -> String? {
        var placeholder: PHObjectPlaceholder?

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                let request: PHAssetChangeRequest?
                switch mediaType {
                case .video:
                    request = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                case .image:
                    request = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
                case .audio:
                    request = nil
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

    private func deleteOriginal(identifier: String) async throws {
        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil)
        guard let asset = fetch.firstObject else { return }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets([asset] as NSArray)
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
