import AVFoundation
import Foundation
import ImageIO
import Observation
import Photos
import os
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
    case notEnoughSpace(String)
    case photosSaveFailed
    case photosDeleteFailed

    var errorDescription: String? {
        switch self {
        case .assetMissing: return String(localized: "The photo could not be found.")
        case .resourceMissing: return String(localized: "No original resource is available for this item.")
        case .encodeFailed(let message): return message ?? String(localized: "Encoding failed.")
        case .notSmaller: return String(localized: "The result saved too little space, so the original was kept.")
        case .notEnoughSpace(let message): return message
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
    var currentFraction: Double = 0 {
        didSet { if isEncoding { lifecycle.update(overallFraction) } }
    }
    var isDownloading = false
    var completedCount = 0
    var failedCount = 0
    var results: [LibraryEncodeResult] = []
    /// Set when the new files were saved but the originals are still there.
    var deleteWarning: String?

    private let lifecycle = EncodeLifecycle()
    private var activeEngine: (any MediaEncoderProtocol)?
    private var activeDownload: AssetDownload?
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
        lifecycle.begin(name: "Minamise.Library", isLong: candidates.contains(where: \.isVideo)) { [weak self] in
            self?.cancel()
        }
        var replacedIdentifiers: [String] = []

        defer {
            lifecycle.end(success: !cancelled)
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
                // The copy we work on plus the result, at worst.
                if let message = MediaImporter.spaceError(
                    needed: candidate.fileSize * 2,
                    available: MediaImporter.availableBytes()
                ) {
                    throw LibraryEncodeError.notEnoughSpace(message)
                }
                let staged = try await stage(candidate, settings: settings)
                defer { try? FileManager.default.removeItem(at: staged) }
                if cancelled || Task.isCancelled { throw CancellationError() }

                let profile = profile(for: candidate)
                // MP4 drops camera details; MOV keeps them.
                let output = MediaImporter.outputURL(
                    for: profile,
                    source: staged,
                    forcedExtension: candidate.isVideo ? "mov" : nil
                )
                defer { try? FileManager.default.removeItem(at: output) }

                let engine = makeEngine(for: profile)
                activeEngine = engine
                let lastEvent = await run(
                    engine: engine,
                    source: staged,
                    destination: output,
                    profile: profile,
                    progressStart: candidate.isInICloud ? 0.5 : 0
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
                // The HDR warning only covers videos that were already on the device.
                let lostUnseenHDR = candidate.isInICloud && candidate.isVideo ? await Self.isHDR(staged) : false
                if Self.mayDeleteOriginal(of: candidate), !lostUnseenHDR {
                    replacedIdentifiers.append(candidate.assetIdentifier)
                }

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
        activeDownload?.cancel()
        activeEngine?.cancel()
    }

    /// Balanced Library Cleaner default: hardware HEVC for video, HEIC for photos.
    func profile(for candidate: LibraryCandidate) -> EncodingProfile {
        let kind: EncodingProfile.Kind = candidate.mediaType == .video ? .highEfficiency : .convertToHEIC
        var profile = EncodingProfile.preset(for: kind)
        profile.qualityCRF = kind.crf(for: 0.5)
        // The result may replace the original, so camera details must survive.
        profile.stripMetadata = false
        return profile
    }

    /// The result is a still, so deleting a Live Photo would lose its motion.
    static func mayDeleteOriginal(of candidate: LibraryCandidate) -> Bool {
        !candidate.isLivePhoto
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

        if candidate.isInICloud {
            isDownloading = true
            // Downloading fills the first half of this item's progress.
            options.progressHandler = { [weak self] fraction in
                Task { @MainActor in
                    guard let self, self.isDownloading else { return }
                    self.currentFraction = fraction / 2
                }
            }
        }
        let download = AssetDownload()
        activeDownload = download
        defer {
            activeDownload = nil
            isDownloading = false
        }
        do {
            try await download.write(resource, to: staged, options: options)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw error
        }
        return staged
    }

    private nonisolated static func isHDR(_ url: URL) async -> Bool {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let formats = try? await track.load(.formatDescriptions)
        else { return false }
        return HDRDetector.kind(for: formats) != nil
    }

    /// Ordinary albums holding the original. Shared albums are left out: adding to
    /// one would publish the new copy to other people.
    private static func albums(containing asset: PHAsset) -> [PHAssetCollection] {
        var albums: [PHAssetCollection] = []
        PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
            .enumerateObjects { album, _, _ in
                if album.assetCollectionSubtype != .albumCloudShared, album.canPerform(.addContent) {
                    albums.append(album)
                }
            }
        return albums
    }

    /// Full-size resources exist only on edited assets and hold what the user sees,
    /// so they win over the unedited original.
    static func preferredTypes(for mediaType: EncodingProfile.MediaType) -> [PHAssetResourceType] {
        mediaType == .video
            ? [.fullSizeVideo, .video]
            : [.fullSizePhoto, .photo, .alternatePhoto]
    }

    nonisolated static func fileSize(_ url: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// A smaller saving than this isn't worth another lossy encode.
    nonisolated static let minimumSavedFraction = 0.1

    /// Last check before a result may replace an original: complete and clearly smaller.
    nonisolated static func validate(
        output: URL,
        against source: URL,
        mediaType: EncodingProfile.MediaType
    ) async throws {
        let outputBytes = fileSize(output)
        guard outputBytes > 0 else { throw LibraryEncodeError.encodeFailed(nil) }
        guard Double(outputBytes) <= Double(fileSize(source)) * (1 - minimumSavedFraction) else {
            throw LibraryEncodeError.notSmaller
        }

        switch mediaType {
        case .image:
            guard let expected = decodedSize(source), decodedSize(output) == expected else {
                throw LibraryEncodeError.encodeFailed(nil)
            }
        case .video:
            guard let expected = try await duration(source, of: .video),
                  let actual = try await duration(output, of: .video),
                  abs(expected - actual) <= 0.5
            else { throw LibraryEncodeError.encodeFailed(nil) }

            // The encoder falls back to silent video when it can't handle the sound.
            if let expected = try await duration(source, of: .audio) {
                guard let actual = try await duration(output, of: .audio),
                      abs(expected - actual) <= 0.5
                else { throw LibraryEncodeError.encodeFailed(nil) }
            }
        case .audio:
            break
        }
    }

    /// Pixel size of a complete, decodable image; nil when it's damaged.
    private nonisolated static func decodedSize(_ url: URL) -> CGSize? {
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, options)
        else { return nil }
        return CGSize(width: image.width, height: image.height)
    }

    /// Length of the first track of this type; nil when there is none.
    private nonisolated static func duration(_ url: URL, of type: AVMediaType) async throws -> Double? {
        guard let track = try await AVURLAsset(url: url).loadTracks(withMediaType: type).first else {
            return nil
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
        profile: EncodingProfile,
        progressStart: Double
    ) async -> EncodingProgress? {
        var last: EncodingProgress?
        for await event in engine.encode(source: source, destination: destination, profile: profile) {
            last = event
            currentFraction = progressStart + event.fraction * (1 - progressStart)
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
    ) async throws -> String {
        let original = PHAsset.fetchAssets(
            withLocalIdentifiers: [candidate.assetIdentifier],
            options: nil
        ).firstObject
        let albums = original.map(Self.albums(containing:)) ?? []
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
                // Keep the original's place in the library.
                if let original {
                    request?.creationDate = original.creationDate
                    request?.location = original.location
                    request?.isFavorite = original.isFavorite
                }
                placeholder = request?.placeholderForCreatedAsset
                if let placeholder {
                    for album in albums {
                        PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
                    }
                }
            } completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? LibraryEncodeError.photosSaveFailed)
                }
            }
        }

        // Photos reports success even when no asset was created.
        guard let identifier = placeholder?.localIdentifier,
              PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).count == 1
        else { throw LibraryEncodeError.photosSaveFailed }
        return identifier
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

/// Copies one Photos resource to a file. Unlike `writeData(for:)`, it can be
/// cancelled, which matters when the item first has to come from iCloud.
final class AssetDownload: @unchecked Sendable {
    private struct State {
        var continuation: CheckedContinuation<Void, Error>?
        var requestID: PHAssetResourceDataRequestID?
        var isFinished = false
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    func write(_ resource: PHAssetResource, to url: URL, options: PHAssetResourceRequestOptions) async throws {
        try Data().write(to: url)
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let alreadyCancelled = state.withLock { state in
                if !state.isFinished { state.continuation = continuation }
                return state.isFinished
            }
            guard !alreadyCancelled else {
                continuation.resume(throwing: CancellationError())
                return
            }
            let id = PHAssetResourceManager.default().requestData(
                for: resource,
                options: options,
                dataReceivedHandler: { [self] data in
                    do {
                        try file.write(contentsOf: data)
                    } catch {
                        finish(error)
                    }
                },
                completionHandler: { [self] error in finish(error) }
            )
            state.withLock { $0.requestID = id }
        }
    }

    func cancel() { finish(CancellationError()) }

    /// Only the first outcome counts; a failure also stops the request.
    private func finish(_ error: Error?) {
        let (continuation, id) = state.withLock { state in
            defer {
                state.continuation = nil
                state.isFinished = true
            }
            return (state.isFinished ? nil : state.continuation, state.requestID)
        }
        guard let continuation else { return }
        if let error {
            if let id { PHAssetResourceManager.default().cancelDataRequest(id) }
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }
}
