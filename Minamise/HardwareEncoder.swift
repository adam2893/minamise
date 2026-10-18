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
        var activeWriter: AVAssetWriter?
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
        let (reader, writer) = state.withLock { s -> (AVAssetReader?, AVAssetWriter?) in
            s.isCancelled = true
            return (s.activeReader, s.activeWriter)
        }

        // Stop pumps promptly. cancelWriting is safe if already finished.
        reader?.cancelReading()
        if let writer, writer.status == .writing {
            writer.cancelWriting()
        }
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
            s.activeWriter = nil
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
        do {
            naturalSize = try await videoTrack.load(.naturalSize)
            nominalFrameRate = try await videoTrack.load(.nominalFrameRate)
            transform = try await videoTrack.load(.preferredTransform)
        } catch {
            finish(continuation, EncodingProgress.failed(String(localized: "can't read video properties")))
            return
        }

        // Orientation pattern A (Apple-recommended):
        //   • Writer dimensions = naturalSize (storage dimensions)
        //   • Writer input transform = preferredTransform (display rotation)
        // Do NOT also bake the transform into width/height — that double-applies.
        // H.264/HEVC require even dimensions.
        // Apply maxResolution downscale if set (longest side).
        var outputWidth = max(2, Int(naturalSize.width.rounded()) & ~1)
        var outputHeight = max(2, Int(naturalSize.height.rounded()) & ~1)
        if profile.maxResolution > 0 {
            let longest = max(outputWidth, outputHeight)
            if longest > profile.maxResolution {
                let scale = Double(profile.maxResolution) / Double(longest)
                outputWidth = max(2, Int(Double(outputWidth) * scale) & ~1)
                outputHeight = max(2, Int(Double(outputHeight) * scale) & ~1)
            }
        }
        let width = outputWidth
        let height = outputHeight

        // --- Video reader output ---
        let videoReaderOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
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
            // Prefer the source stream's sample rate / channel count for AAC.
            if let formatDescriptions = try? await audioTrack.load(.formatDescriptions),
               let formatDescription = formatDescriptions.first,
               let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)?.pointee {
                if asbd.mSampleRate > 0 { audioSampleRate = asbd.mSampleRate }
                if asbd.mChannelsPerFrame > 0 {
                    // AAC encoder is happiest with mono or stereo.
                    audioChannels = min(2, max(1, Int(asbd.mChannelsPerFrame)))
                }
            }

            // Decompress to interleaved 16-bit LPCM so AVAssetWriter can re-encode to AAC.
            // (nil outputSettings would pass compressed packets, which AAC settings reject.)
            let pcmSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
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

        guard let writer = try? AVAssetWriter(outputURL: destination, fileType: .mp4) else {
            finish(continuation, EncodingProgress.failed(String(localized: "can't create output file")))
            return
        }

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
        // VideoToolbox uses bitrate, not CRF. Map CRF 0-51 to bitrate.
        // If targetFileSizeBytes is set, compute bitrate from target/duration instead.
        let bitrate: Int
        if profile.targetFileSizeBytes > 0, totalSeconds > 0 {
            // Target bitrate = (targetBytes * 8) / duration, minus 10% for container overhead.
            let targetBits = Double(profile.targetFileSizeBytes) * 8.0 * 0.9
            bitrate = max(100_000, Int(targetBits / totalSeconds))
        } else if let crf = profile.qualityCRF {
            let ratio = 1.0 - (Double(min(max(crf, 0), 51)) / 51.0)
            bitrate = 500_000 + Int(ratio * 11_500_000)  // 500kbps .. 12Mbps
        } else {
            bitrate = 3_000_000  // 3 Mbps default
        }

        let frameRate = max(1, Int(nominalFrameRate.rounded()))
        let videoCompressionProps: [String: Any] = [
            AVVideoAverageBitRateKey: bitrate,
            AVVideoExpectedSourceFrameRateKey: frameRate,
            AVVideoMaxKeyFrameIntervalKey: frameRate * 2,
        ]

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: videoCompressionProps,
        ]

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
                AVEncoderBitRateKey: 128_000,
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

        // Publish reader/writer so cancel() can stop them.
        let alreadyCancelled = state.withLock { s -> Bool in
            s.activeReader = reader
            s.activeWriter = writer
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
            finish(continuation, EncodingProgress.failed(String(localized: "can't start reading") + " — \(err)"))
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
            s.activeWriter = nil
        }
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
