import Foundation
@preconcurrency import AVFoundation
import os

/// Hardware-accelerated H.264 / H.265 encoder using native AVAssetReader →
/// AVAssetWriter (VideoToolbox silicon underneath).
///
/// This does NOT depend on FFmpeg at all — it uses Apple's native frameworks
/// directly, which are always available on iOS. This is roughly 100× faster
/// than software x264/x265 and avoids thermal throttling.
///
/// Progress is reported via the asset reader's time output mapped against
/// the source duration, so the UI gets a live ProgressView.
final class HardwareEncoder: MediaEncoderProtocol, @unchecked Sendable {

    private let codec: AVVideoCodecType

    /// Shared state for cooperative cancel across the encode pumps.
    private struct IOState {
        var isCancelled = false
        var activeReader: AVAssetReader?
    }
    private let state = OSAllocatedUnfairLock(initialState: IOState())

    init(codec: AVVideoCodecType) {
        self.codec = codec
    }

    var codecID: String {
        switch codec {
        case .h264: return "h264"
        case .hevc: return "hevc"
        default:    return "unknown"
        }
    }

    func cancel() {
        let reader = state.withLock { s -> AVAssetReader? in
            s.isCancelled = true
            return s.activeReader
        }

        // Only stop reading here. Cancelling the writer now would stop AVFoundation
        // calling the pumps, so the stream would never finish; the completion step
        // cancels the writer once both pumps have ended.
        reader?.cancelReading()
    }

    func encode(
        source: URL,
        destination: URL,
        profile: EncodingProfile
    ) -> AsyncStream<EncodingProgress> {

        // Reset cancel flag for a fresh encode on this engine instance.
        state.withLock { s in
            s.isCancelled = false
            s.activeReader = nil
        }

        return AsyncStream<EncodingProgress>(bufferingPolicy: .unbounded) { [weak self] continuation in

            continuation.yield(EncodingProgress.running(fraction: 0, message: String(localized: "Starting video encode…")))

            Task { [weak self] in
                await self?.runEncode(
                    source: source,
                    destination: destination,
                    profile: profile,
                    continuation: continuation
                )
            }

            continuation.onTermination = { [weak self] _ in
                self?.cancel()
            }
        }
    }

    // MARK: - Core encode

    private func runEncode(
        source: URL,
        destination: URL,
        profile: EncodingProfile,
        continuation: AsyncStream<EncodingProgress>.Continuation
    ) async {

        let asset = AVURLAsset(url: source)

        // Load duration for progress.
        let totalDuration: CMTime
        do {
            let dur = try await asset.load(.duration)
            totalDuration = dur
        } catch {
            totalDuration = .invalid
        }
        let totalSeconds = CMTimeGetSeconds(totalDuration)

        // --- Set up AVAssetReader ---
        guard let reader = try? AVAssetReader(asset: asset) else {
            finish(continuation, EncodingProgress.failed(String(localized: "can't open source file")))
            return
        }

        // Apply trim range if set.
        if profile.isTrimmed, profile.hasValidTrim {
            let start = CMTime(seconds: profile.trimStart, preferredTimescale: 600)
            let end: CMTime
            if profile.trimEnd > 0 {
                end = CMTime(seconds: profile.trimEnd, preferredTimescale: 600)
            } else {
                end = totalDuration
            }
            reader.timeRange = CMTimeRange(start: start, end: end)
        }

        // Progress is measured against the read window, not the whole asset.
        let trimStartRaw = CMTimeGetSeconds(reader.timeRange.start)
        let trimStartSeconds = trimStartRaw.isFinite ? trimStartRaw : 0
        let trimWindowSeconds = CMTimeGetSeconds(reader.timeRange.duration)

        // Load video tracks.
        let videoTracks: [AVAssetTrack]
        do {
            videoTracks = try await asset.loadTracks(withMediaType: .video)
        } catch {
            finish(continuation, EncodingProgress.failed(String(localized: "no video track found")))
            return
        }

        guard let videoTrack = videoTracks.first else {
            finish(continuation, EncodingProgress.failed(String(localized: "no video track found")))
            return
        }

        // Load track properties async.
        let naturalSize: CGSize
        let nominalFrameRate: Float
        let transform: CGAffineTransform
        let sourceBitrate: Float
        let isHDR: Bool
        do {
            naturalSize = try await videoTrack.load(.naturalSize)
            nominalFrameRate = try await videoTrack.load(.nominalFrameRate)
            transform = try await videoTrack.load(.preferredTransform)
            sourceBitrate = try await videoTrack.load(.estimatedDataRate)
            isHDR = HDRDetector.kind(for: try await videoTrack.load(.formatDescriptions)) != nil
        } catch {
            finish(continuation, EncodingProgress.failed(String(localized: "can't read video properties")))
            return
        }

        // Orientation pattern A (Apple-recommended):
        //   • Writer dimensions = naturalSize (storage dimensions)
        //   • Writer input transform = preferredTransform (display rotation)
        // Do NOT also bake the transform into width/height — that double-applies.
        // H.264/HEVC require even dimensions.
        let (width, height) = Self.outputSize(for: naturalSize, maxResolution: profile.maxResolution)

        // --- Video reader output ---
        let videoReaderOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [
                // HDR stays 10-bit until the writer converts it to SDR.
                kCVPixelBufferPixelFormatTypeKey as String: isHDR
                    ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
                    : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            ]
        )
        videoReaderOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoReaderOutput) else {
            finish(continuation, EncodingProgress.failed(String(localized: "can't add video reader output")))
            return
        }
        reader.add(videoReaderOutput)

        // --- Audio reader (optional) — decompress to LPCM for AAC re-encode ---
        let audioTracks: [AVAssetTrack]
        do {
            audioTracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            audioTracks = []
        }

        var audioReaderOutput: AVAssetReaderTrackOutput?
        var audioSampleRate: Double = 44_100
        var audioChannels: Int = 2

        if let audioTrack = audioTracks.first {
            if let formatDescriptions = try? await audioTrack.load(.formatDescriptions),
               let formatDescription = formatDescriptions.first,
               let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)?.pointee {
                audioSampleRate = Self.aacSampleRate(for: asbd.mSampleRate)
                if asbd.mChannelsPerFrame > 0 {
                    // AAC encoder is happiest with mono or stereo.
                    audioChannels = min(2, max(1, Int(asbd.mChannelsPerFrame)))
                }
            }

            // Decompress to interleaved 16-bit LPCM so AVAssetWriter can re-encode to AAC.
            // (nil outputSettings would pass compressed packets, which AAC settings reject.)
            let pcmSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: audioSampleRate,
                AVNumberOfChannelsKey: audioChannels,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsNonInterleaved: false,
            ]
            let aro = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: pcmSettings)
            aro.alwaysCopiesSampleData = false
            if reader.canAdd(aro) {
                reader.add(aro)
                audioReaderOutput = aro
            }
        }

        // --- Set up AVAssetWriter ---
        // Remove any leftover partial file at the destination.
        try? FileManager.default.removeItem(at: destination)

        let fileType: AVFileType = destination.pathExtension.lowercased() == "mov" ? .mov : .mp4
        guard let writer = try? AVAssetWriter(outputURL: destination, fileType: fileType) else {
            finish(continuation, EncodingProgress.failed(String(localized: "can't create output file")))
            return
        }

        writer.shouldOptimizeForNetworkUse = true

        // AVAssetWriter does not auto-copy source metadata — set it explicitly.
        if profile.stripMetadata {
            writer.metadata = []
        } else if let sourceItems = try? await asset.load(.metadata) {
            // Mutable copies are what the writer accepts most reliably.
            writer.metadata = sourceItems.compactMap { item -> AVMetadataItem? in
                guard let mutable = item.mutableCopy() as? AVMutableMetadataItem else {
                    return item
                }
                return mutable
            }
        }

        // --- Video writer input ---
        let audioBitrate = audioChannels == 1 ? 64_000 : 128_000
        let bitrate = Self.videoBitrate(
            for: profile,
            sourceSize: naturalSize,
            frameRate: Double(nominalFrameRate),
            sourceBitrate: Double(sourceBitrate),
            sourceDuration: totalSeconds.isFinite ? totalSeconds : nil,
            audioBitrate: audioReaderOutput == nil ? 0 : audioBitrate
        )

        let frameRate = max(1, Int(nominalFrameRate.rounded()))
        let videoCompressionProps: [String: Any] = [
            AVVideoAverageBitRateKey: bitrate,
            AVVideoExpectedSourceFrameRateKey: frameRate,
            AVVideoMaxKeyFrameIntervalKey: frameRate * 2,
        ]

        var videoSettings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: videoCompressionProps,
        ]
        if isHDR {
            // Makes the writer tone-map; otherwise 8-bit output keeps an HDR tag.
            videoSettings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ]
        }

        let videoWriterInput = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: videoSettings
        )
        videoWriterInput.expectsMediaDataInRealTime = false
        // Display orientation lives on the track transform — not in width/height.
        videoWriterInput.transform = transform

        guard writer.canAdd(videoWriterInput) else {
            finish(continuation, EncodingProgress.failed(String(localized: "can't add video writer input")))
            return
        }
        writer.add(videoWriterInput)

        // --- Audio writer input (re-encode LPCM → AAC) ---
        var audioWriterInput: AVAssetWriterInput?
        if audioReaderOutput != nil {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: audioSampleRate,
                AVNumberOfChannelsKey: audioChannels,
                AVEncoderBitRateKey: audioBitrate,
            ]
            let awi = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: audioSettings
            )
            awi.expectsMediaDataInRealTime = false
            if writer.canAdd(awi) {
                writer.add(awi)
                audioWriterInput = awi
            } else {
                // Video-only fallback if AAC setup is rejected.
                audioReaderOutput = nil
            }
        }

        // Publish the reader so cancel() can stop it.
        let alreadyCancelled = state.withLock { s -> Bool in
            s.activeReader = reader
            return s.isCancelled
        }

        if alreadyCancelled {
            finish(continuation, EncodingProgress.cancelled())
            return
        }

        // --- Start ---
        guard writer.startWriting() else {
            let err = writer.error?.localizedDescription ?? "unknown error"
            finish(continuation, EncodingProgress.failed(String(localized: "can't start writing") + " — \(err)"))
            return
        }
        guard reader.startReading() else {
            let err = reader.error?.localizedDescription ?? "unknown error"
            writer.cancelWriting()
            finish(continuation, cancelled
                ? EncodingProgress.cancelled()
                : EncodingProgress.failed(String(localized: "can't start reading") + " — \(err)"))
            return
        }
        // Samples keep their source timestamps, so the session must start at the
        // first sample we read. Starting at zero inserts a blank edit when trimmed.
        writer.startSession(atSourceTime: reader.timeRange.start)

        // AVFoundation's readiness API is queue-based; these serial queues are
        // the only place GCD is required on the encode path.
        let videoQueue = DispatchQueue(label: "minamise.video")
        let audioQueue = DispatchQueue(label: "minamise.audio")
        let startTime = Date.now
        let pumpGroup = DispatchGroup()

        // Video pump
        pumpGroup.enter()
        videoWriterInput.requestMediaDataWhenReady(on: videoQueue) { [weak self] in
            guard let self else {
                videoWriterInput.markAsFinished()
                pumpGroup.leave()
                return
            }

            while videoWriterInput.isReadyForMoreMediaData {
                if self.cancelled {
                    videoWriterInput.markAsFinished()
                    pumpGroup.leave()
                    return
                }

                if let sample = videoReaderOutput.copyNextSampleBuffer() {
                    let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                    if totalSeconds > 0 {
                        let window = (trimWindowSeconds.isFinite && trimWindowSeconds > 0)
                            ? trimWindowSeconds
                            : totalSeconds
                        let pointSeconds = CMTimeGetSeconds(pts)
                        let frac = min(1.0, max(0.0, (pointSeconds - trimStartSeconds) / window))
                        let elapsed = Date.now.timeIntervalSince(startTime)
                        let speed = elapsed > 0 ? pointSeconds / elapsed : 0
                        continuation.yield(EncodingProgress.running(
                            fraction: frac,
                            timeSeconds: CMTimeGetSeconds(pts),
                            speed: speed
                        ))
                    }
                    if !videoWriterInput.append(sample) {
                        videoWriterInput.markAsFinished()
                        pumpGroup.leave()
                        return
                    }
                } else {
                    videoWriterInput.markAsFinished()
                    pumpGroup.leave()
                    return
                }
            }
        }

        // Audio pump
        if let audioInput = audioWriterInput, let audioRO = audioReaderOutput {
            pumpGroup.enter()
            audioInput.requestMediaDataWhenReady(on: audioQueue) { [weak self] in
                guard let self else {
                    audioInput.markAsFinished()
                    pumpGroup.leave()
                    return
                }

                while audioInput.isReadyForMoreMediaData {
                    if self.cancelled {
                        audioInput.markAsFinished()
                        pumpGroup.leave()
                        return
                    }

                    if let sample = audioRO.copyNextSampleBuffer() {
                        if !audioInput.append(sample) {
                            audioInput.markAsFinished()
                            pumpGroup.leave()
                            return
                        }
                    } else {
                        audioInput.markAsFinished()
                        pumpGroup.leave()
                        return
                    }
                }
            }
        }

        // Wait for both pumps to finish, then finalize.
        pumpGroup.notify(queue: .global()) { [weak self] in
            guard let self else {
                continuation.finish()
                return
            }

            let wasCancelled = self.cancelled

            // If still reading, stop. (cancel() may already have done this.)
            if reader.status == .reading {
                reader.cancelReading()
            }

            if wasCancelled {
                if writer.status == .writing {
                    writer.cancelWriting()
                }
                // Best-effort cleanup of partial output.
                try? FileManager.default.removeItem(at: destination)
                self.clearActiveIO()
                self.finish(continuation, EncodingProgress.cancelled())
                return
            }

            // A failed read also ends the pumps early. Finishing the writer would
            // turn that into a playable but truncated "success".
            if reader.status == .failed {
                let err = reader.error?.localizedDescription ?? "unknown error"
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: destination)
                Diagnostics.error(
                    "Hardware encode read failed",
                    category: .hardware,
                    metadata: ["detail": err]
                )
                self.finish(continuation, EncodingProgress.failed(err))
                return
            }

            writer.finishWriting {
                self.clearActiveIO()

                switch writer.status {
                case .completed:
                    Diagnostics.info("Hardware encode succeeded", category: .hardware)
                    continuation.yield(EncodingProgress.succeeded())
                case .cancelled:
                    try? FileManager.default.removeItem(at: destination)
                    Diagnostics.info("Hardware encode cancelled", category: .hardware)
                    continuation.yield(EncodingProgress.cancelled())
                default:
                    let err = writer.error?.localizedDescription
                        ?? reader.error?.localizedDescription
                        ?? "unknown error"
                    try? FileManager.default.removeItem(at: destination)
                    Diagnostics.error(
                        "Hardware encode failed",
                        category: .hardware,
                        metadata: ["detail": err]
                    )
                    continuation.yield(EncodingProgress.failed(err))
                }
                continuation.finish()
            }
        }
    }

    // MARK: - Helpers

    private var cancelled: Bool {
        state.withLock { $0.isCancelled }
    }

    private func clearActiveIO() {
        state.withLock { s in
            s.activeReader = nil
        }
    }

    /// Even output dimensions, capped on the shorter side ("720p" = 1280×720).
    static func outputSize(for source: CGSize, maxResolution: Int) -> (width: Int, height: Int) {
        let shortest = Double(min(source.width, source.height))
        let cap = Double(maxResolution)
        let scale = cap > 0 && shortest > cap ? cap / shortest : 1
        func even(_ side: CGFloat) -> Int { max(2, Int((Double(side) * scale).rounded()) & ~1) }
        return (even(source.width), even(source.height))
    }

    /// VideoToolbox takes a bitrate, not a CRF. Quality maps to 0.5–12 Mbps at
    /// 1080p30, scales with frame size and rate, and never exceeds what the source
    /// spends, so a re-encode can't grow the file. A target size replaces quality.
    static func videoBitrate(
        for profile: EncodingProfile,
        sourceSize: CGSize,
        frameRate: Double,
        sourceBitrate: Double,
        sourceDuration: Double?,
        audioBitrate: Int
    ) -> Int {
        let output = outputSize(for: sourceSize, maxResolution: profile.maxResolution)
        let outputPixels = Double(output.width * output.height)
        let sourcePixels = max(1, Double(sourceSize.width * sourceSize.height))
        // Bitrate needs grow slower than pixel count.
        let ceiling = sourceBitrate > 0
            ? sourceBitrate * pow(min(1, outputPixels / sourcePixels), 0.75)
            : .infinity

        if profile.targetFileSizeBytes > 0,
           let duration = profile.encodedDuration(of: sourceDuration) {
            // Keep 10% back for container overhead and rate-control overshoot.
            let total = Double(profile.targetFileSizeBytes) * 8 * 0.9 / duration
            return max(100_000, Int(min(total - Double(audioBitrate), ceiling)))
        }

        let quality = 1 - Double(min(max(profile.qualityCRF ?? 26, 0), 51)) / 51
        let scale = pow(outputPixels * max(1, frameRate) / (1920 * 1080 * 30), 0.75)
        let wanted = (500_000 + quality * 11_500_000) * scale
        return max(100_000, Int(min(wanted, ceiling * (0.4 + 0.6 * quality))))
    }

    /// AAC raises an exception above 48 kHz and rejects our bitrates at telephone
    /// rates, so resample to a rate it always accepts.
    static func aacSampleRate(for sourceRate: Double) -> Double {
        sourceRate >= 48_000 ? 48_000 : 44_100
    }

    private func finish(
        _ continuation: AsyncStream<EncodingProgress>.Continuation,
        _ progress: EncodingProgress
    ) {
        clearActiveIO()
        continuation.yield(progress)
        continuation.finish()
    }

    // MARK: - Convenience factory

    static func encoder(for profile: EncodingProfile) -> HardwareEncoder? {
        guard profile.engine == .hardware else { return nil }
        switch profile.id {
        case .highEfficiency:   return HardwareEncoder(codec: .hevc)
        case .maxCompatibility: return HardwareEncoder(codec: .h264)
        default:                return nil
        }
    }
}
