import XCTest
import AVFoundation
import CoreGraphics
@testable import Minamise

final class HardwareEncoderTests: XCTestCase {

    func testTrimmedEncodeStartsAtTrimPoint() async throws {
        let source = try makeVideo(seconds: 2)
        defer { try? FileManager.default.removeItem(at: source) }
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("hw-trim-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: output) }

        var profile = EncodingProfile.preset(for: .maxCompatibility)
        profile.trimStart = 1
        profile.trimEnd = 2
        profile.qualityCRF = 28

        let events = await run(
            HardwareEncoder(codec: .h264),
            source: source,
            destination: output,
            profile: profile
        )
        XCTAssertEqual(events.last?.phase, .succeeded, events.last?.message ?? "no terminal event")

        let duration = try await AVURLAsset(url: output).load(.duration)
        XCTAssertEqual(CMTimeGetSeconds(duration), 1.0, accuracy: 0.2)
    }

    func testCameraDetailsSurviveWhenNotStripped() async throws {
        let make = AVMutableMetadataItem()
        make.identifier = .quickTimeMetadataMake
        make.value = "TestCamera" as NSString
        make.dataType = kCMMetadataBaseDataType_UTF8 as String
        let source = try makeVideo(seconds: 1, metadata: [make])
        defer { try? FileManager.default.removeItem(at: source) }
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("hw-meta-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: output) }

        var profile = EncodingProfile.preset(for: .highEfficiency)
        profile.stripMetadata = false
        let events = await run(HardwareEncoder(codec: .hevc), source: source, destination: output, profile: profile)
        XCTAssertEqual(events.last?.phase, .succeeded, events.last?.message ?? "no terminal event")

        var values: [String] = []
        for item in try await AVURLAsset(url: output).load(.metadata) {
            if let value = try await item.load(.stringValue) { values.append(value) }
        }
        XCTAssertTrue(values.contains("TestCamera"), "\(values)")
    }

    func testDateAndPlaceSurviveInMP4() async throws {
        func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
            return item
        }
        let source = try makeVideo(seconds: 1, metadata: [
            item(.quickTimeMetadataCreationDate, "2024-03-02T10:11:12+0700"),
            item(.quickTimeMetadataLocationISO6709, "+13.7563+100.5018/"),
        ])
        defer { try? FileManager.default.removeItem(at: source) }

        for strip in [false, true] {
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent("hw-place-\(UUID().uuidString).mp4")
            defer { try? FileManager.default.removeItem(at: output) }
            var profile = EncodingProfile.preset(for: .highEfficiency)
            profile.stripMetadata = strip
            let events = await run(HardwareEncoder(codec: .hevc), source: source, destination: output, profile: profile)
            XCTAssertEqual(events.last?.phase, .succeeded, events.last?.message ?? "no terminal event")

            let captured = await MinamiseViewModel.captureInfo(of: output)
            if strip {
                XCTAssertNil(captured.date)
                XCTAssertNil(captured.location)
            } else {
                XCTAssertEqual(captured.date, ISO8601DateFormatter().date(from: "2024-03-02T10:11:12+07:00"))
                XCTAssertEqual(captured.location?.coordinate.latitude ?? 0, 13.7563, accuracy: 0.001)
                XCTAssertEqual(captured.location?.coordinate.longitude ?? 0, 100.5018, accuracy: 0.001)
            }
        }
    }

    func testDownscaledEncodeSucceeds() async throws {
        let source = try makeVideo(seconds: 1)
        defer { try? FileManager.default.removeItem(at: source) }
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("hw-scale-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: output) }

        var profile = EncodingProfile.preset(for: .maxCompatibility)
        profile.maxResolution = 160
        profile.qualityCRF = 28

        let events = await run(
            HardwareEncoder(codec: .h264),
            source: source,
            destination: output,
            profile: profile
        )
        XCTAssertEqual(events.last?.phase, .succeeded, events.last?.message ?? "no terminal event")

        let asset = AVURLAsset(url: output)
        let track = try await asset.loadTracks(withMediaType: .video).first
        let size = try await track?.load(.naturalSize)
        XCTAssertNotNil(size)
        XCTAssertEqual(min(size!.width, size!.height), 160)
    }

    func testTruncatedSourceFailsInsteadOfSavingPartialVideo() async throws {
        let source = try makeVideo(seconds: 4)
        defer { try? FileManager.default.removeItem(at: source) }
        let data = try Data(contentsOf: source)
        try data.prefix(data.count / 2).write(to: source)
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("hw-trunc-\(UUID().uuidString).mp4")

        let events = await run(
            HardwareEncoder(codec: .h264),
            source: source,
            destination: output,
            profile: EncodingProfile.preset(for: .maxCompatibility)
        )
        XCTAssertEqual(events.last?.phase, .failed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testCancelEndsTheStream() async throws {
        let source = try makeVideo(seconds: 10)
        defer { try? FileManager.default.removeItem(at: source) }
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("hw-cancel-\(UUID().uuidString).mp4")
        let encoder = HardwareEncoder(codec: .h264)
        let ended = expectation(description: "stream ended")

        let task = Task { () -> EncodingPhase? in
            var last: EncodingPhase?
            for await event in encoder.encode(
                source: source,
                destination: output,
                profile: EncodingProfile.preset(for: .maxCompatibility)
            ) {
                last = event.phase
                if event.fraction >= 0.1 { encoder.cancel() }
            }
            ended.fulfill()
            return last
        }
        await fulfillment(of: [ended], timeout: 10)
        task.cancel()
        let phase = await task.value
        XCTAssertEqual(phase, .cancelled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    // MARK: - Encoder settings

    private func bitrate(
        _ profile: EncodingProfile,
        source: Double,
        size: CGSize = CGSize(width: 1920, height: 1080)
    ) -> Int {
        HardwareEncoder.videoBitrate(
            for: profile,
            sourceSize: size,
            frameRate: 30,
            sourceBitrate: source,
            sourceDuration: 20,
            audioBitrate: 128_000
        )
    }

    func testBitrateNeverExceedsSource() {
        var profile = EncodingProfile.preset(for: .highEfficiency)
        for crf in [0, 26, 51] {
            profile.qualityCRF = crf
            XCTAssertLessThanOrEqual(bitrate(profile, source: 900_000), 900_000)
        }
        profile.targetFileSizeBytes = 20_000_000
        XCTAssertLessThanOrEqual(bitrate(profile, source: 900_000), 900_000)
    }

    func testBitrateScalesWithResolution() {
        var profile = EncodingProfile.preset(for: .highEfficiency)
        profile.qualityCRF = 26
        let hd = bitrate(profile, source: 0)
        let uhd = bitrate(profile, source: 0, size: CGSize(width: 3840, height: 2160))
        XCTAssertGreaterThan(uhd, hd * 2)
    }

    func testTargetSizeUsesTrimWindowAndLeavesRoomForAudio() {
        var profile = EncodingProfile.preset(for: .highEfficiency)
        profile.targetFileSizeBytes = 2_000_000
        profile.trimStart = 5
        profile.trimEnd = 10
        // 2 MB * 8 * 0.9 / 5 s, minus 128k audio.
        XCTAssertEqual(bitrate(profile, source: 0), 2_752_000)
    }

    func testResolutionCapUsesShorterSide() {
        let landscape = HardwareEncoder.outputSize(for: CGSize(width: 1920, height: 1080), maxResolution: 720)
        XCTAssertEqual([landscape.width, landscape.height], [1280, 720])
        let portrait = HardwareEncoder.outputSize(for: CGSize(width: 1080, height: 1920), maxResolution: 720)
        XCTAssertEqual([portrait.width, portrait.height], [720, 1280])
        let small = HardwareEncoder.outputSize(for: CGSize(width: 640, height: 360), maxResolution: 720)
        XCTAssertEqual([small.width, small.height], [640, 360])
    }

    func testAACSampleRateStaysInSupportedRange() {
        XCTAssertEqual(HardwareEncoder.aacSampleRate(for: 96_000), 48_000)
        XCTAssertEqual(HardwareEncoder.aacSampleRate(for: 44_100), 44_100)
        XCTAssertEqual(HardwareEncoder.aacSampleRate(for: 8_000), 44_100)
    }

    // MARK: - Helpers

    private func run(
        _ encoder: HardwareEncoder,
        source: URL,
        destination: URL,
        profile: EncodingProfile
    ) async -> [EncodingProgress] {
        var events: [EncodingProgress] = []
        for await event in encoder.encode(source: source, destination: destination, profile: profile) {
            events.append(event)
        }
        return events
    }

    private func makeVideo(seconds: Double, metadata: [AVMetadataItem] = []) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("hw-src-\(UUID().uuidString).mov")
        let size = CGSize(width: 320, height: 240)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // Index first, so a truncated copy still opens.
        writer.shouldOptimizeForNetworkUse = true
        writer.metadata = metadata
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height),
            ]
        )
        guard writer.canAdd(input) else { throw VideoError.writer }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? VideoError.writer }
        writer.startSession(atSourceTime: .zero)

        let fps: Int32 = 30
        let frames = Int(seconds * Double(fps))
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData { usleep(1_000) }
            let buffer = try makePixelBuffer(size: size, fill: CGFloat(frame) / CGFloat(max(frames, 1)))
            let time = CMTime(value: CMTimeValue(frame), timescale: fps)
            guard adaptor.append(buffer, withPresentationTime: time) else {
                throw writer.error ?? VideoError.append
            }
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else { throw writer.error ?? VideoError.writer }
        return url
    }

    private func makePixelBuffer(size: CGSize, fill: CGFloat) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            Int(size.width),
            Int(size.height),
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &buffer
        )
        guard status == kCVReturnSuccess, let pixelBuffer = buffer else { throw VideoError.pixelBuffer }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
        )
        context?.setFillColor(CGColor(red: fill, green: 0.35, blue: 0.65, alpha: 1))
        context?.fill(CGRect(origin: .zero, size: size))
        return pixelBuffer
    }

    private enum VideoError: Error {
        case writer
        case append
        case pixelBuffer
    }
}
