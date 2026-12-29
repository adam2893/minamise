import AVFoundation
import UIKit
import XCTest
@testable import Minamise

@MainActor
final class LibraryEncodeCoordinatorTests: XCTestCase {

    private func candidate(media: EncodingProfile.MediaType) -> LibraryCandidate {
        LibraryCandidate(
            assetIdentifier: "asset",
            displayName: "asset",
            pixelWidth: 1920,
            pixelHeight: 1080,
            creationDate: nil,
            snapshot: LibraryAssetSnapshot(mediaType: media, fileSize: 10_000_000, duration: 30)
        )
    }

    func testBalancedProfileMapping() {
        let coordinator = LibraryEncodeCoordinator()

        let video = coordinator.profile(for: candidate(media: .video))
        XCTAssertEqual(video.id, .highEfficiency)
        XCTAssertFalse(video.stripMetadata)
        XCTAssertNotNil(video.qualityCRF)

        let photo = coordinator.profile(for: candidate(media: .image))
        XCTAssertEqual(photo.id, .convertToHEIC)
        XCTAssertFalse(photo.stripMetadata)
    }

    func testOverallFraction() {
        let coordinator = LibraryEncodeCoordinator()
        coordinator.totalCount = 4
        coordinator.completedCount = 1
        coordinator.failedCount = 1
        coordinator.currentFraction = 0.5

        XCTAssertEqual(coordinator.overallFraction, 0.625, accuracy: 0.0001)
    }

    func testEditedVersionIsPreferredOverOriginal() {
        XCTAssertEqual(LibraryEncodeCoordinator.preferredTypes(for: .image).first, .fullSizePhoto)
        XCTAssertEqual(LibraryEncodeCoordinator.preferredTypes(for: .video).first, .fullSizeVideo)
    }

    func testLivePhotoOriginalIsNeverDeleted() {
        let live = LibraryCandidate(
            assetIdentifier: "live", displayName: nil, pixelWidth: 1, pixelHeight: 1, creationDate: nil,
            snapshot: LibraryAssetSnapshot(mediaType: .image, fileSize: 1, isLivePhoto: true)
        )
        XCTAssertFalse(LibraryEncodeCoordinator.mayDeleteOriginal(of: live))
        XCTAssertTrue(LibraryEncodeCoordinator.mayDeleteOriginal(of: candidate(media: .image)))
    }

    func testPhotoMustBeCompleteAndClearlySmaller() async throws {
        let source = try jpeg(side: 256, padding: 40_000)
        let good = try jpeg(side: 256)
        try await LibraryEncodeCoordinator.validate(output: good, against: source, mediaType: .image)

        let wrongSize = try jpeg(side: 128)
        // HEIC, because that is what Library Cleaner writes.
        let truncated = temporaryURL("heic")
        XCTAssertTrue(ImageIOTranscoder.convert(
            from: good, to: truncated, type: .heic, lossyQuality: 0.8, stripMetadata: false
        ))
        try await LibraryEncodeCoordinator.validate(output: truncated, against: source, mediaType: .image)
        let data = try Data(contentsOf: truncated)
        try data.prefix(data.count / 2).write(to: truncated)
        let garbage = try jpeg(side: 256)
        try Data(count: 50).write(to: garbage)
        let empty = try jpeg(side: 256)
        try Data().write(to: empty)
        // A valid image only about 5% smaller.
        let size = LibraryEncodeCoordinator.fileSize(source)
        let base = LibraryEncodeCoordinator.fileSize(good)
        let barelySmaller = try jpeg(side: 256, padding: Int(Double(size) * 0.95) - Int(base))

        for output in [wrongSize, truncated, garbage, empty, barelySmaller, source] {
            await assertRejected(output, against: source, mediaType: .image)
        }
    }

    func testVideoThatLostItsSoundIsRejected() async throws {
        let silent = try await movie(withSound: false, padding: 0)
        let withSound = try await movie(withSound: true, padding: 0)
        let source = try await movie(withSound: true, padding: 2_000_000)

        try await LibraryEncodeCoordinator.validate(output: withSound, against: source, mediaType: .video)
        await assertRejected(silent, against: source, mediaType: .video)
    }

    // MARK: - Helpers

    private func assertRejected(
        _ output: URL,
        against source: URL,
        mediaType: EncodingProfile.MediaType,
        line: UInt = #line
    ) async {
        do {
            try await LibraryEncodeCoordinator.validate(output: output, against: source, mediaType: mediaType)
            XCTFail("\(output.lastPathComponent) must not replace the original", line: line)
        } catch {}
    }

    private func temporaryURL(_ ext: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ext)")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// Bytes after the end-of-image marker change the size but not the picture.
    private func jpeg(side: CGFloat, padding: Int = 0) throws -> URL {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image {
            for step in 0..<16 {
                UIColor(hue: CGFloat(step) / 16, saturation: 1, brightness: 1, alpha: 1).setFill()
                $0.fill(CGRect(x: 0, y: side / 16 * CGFloat(step), width: side, height: side / 16))
            }
        }
        let url = temporaryURL("jpg")
        try (try XCTUnwrap(image.jpegData(compressionQuality: 0.9)) + Data(count: padding)).write(to: url)
        return url
    }

    /// One second of blank video. Padding is a trailing `free` atom, which players skip.
    private func movie(withSound: Bool, padding: Int) async throws -> URL {
        let url = temporaryURL("mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        writer.add(video)
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
        ])
        if withSound { writer.add(audio) }
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        var pixels: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &pixels)
        for frame in 0..<30 {
            while !video.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            XCTAssertTrue(adaptor.append(
                try XCTUnwrap(pixels), withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30)
            ))
        }
        video.markAsFinished()
        if withSound {
            while !audio.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            XCTAssertTrue(audio.append(try silence()))
            audio.markAsFinished()
        }
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)

        if padding > 0 {
            var atom = withUnsafeBytes(of: UInt32(padding).bigEndian) { Data($0) }
            atom.append(Data("free".utf8))
            atom.append(Data(count: padding - 8))
            try (try Data(contentsOf: url) + atom).write(to: url)
        }
        return url
    }

    /// One second of 16-bit mono silence.
    private func silence() throws -> CMSampleBuffer {
        let frames = 44_100
        let format = try CMAudioFormatDescription(
            audioStreamBasicDescription: AudioStreamBasicDescription(
                mSampleRate: 44_100, mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
                mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
                mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
            )
        )
        let block = try CMBlockBuffer(length: frames * 2)
        try block.fillDataBytes(with: 0)
        return try CMSampleBuffer(
            dataBuffer: block,
            formatDescription: format,
            numSamples: frames,
            presentationTimeStamp: .zero,
            packetDescriptions: []
        )
    }
}
