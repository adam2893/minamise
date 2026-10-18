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
        XCTAssertLessThanOrEqual(max(size!.width, size!.height), 161)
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

    private func makeVideo(seconds: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("hw-src-\(UUID().uuidString).mov")
        let size = CGSize(width: 320, height: 240)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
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
