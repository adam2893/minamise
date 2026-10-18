import XCTest
@testable import Minamise

final class EncodingProfileTests: XCTestCase {

    func testCRFMapsSmallestToUpperBound() {
        // fraction 0 = Smallest → upper bound of range
        XCTAssertEqual(EncodingProfile.Kind.highEfficiency.crf(for: 0), 51)
        XCTAssertEqual(EncodingProfile.Kind.nextGenWeb.crf(for: 0), 63)
        XCTAssertEqual(EncodingProfile.Kind.convertToJPEG.crf(for: 0), 31)
        XCTAssertEqual(EncodingProfile.Kind.convertToHEIC.crf(for: 0), 100)
        XCTAssertEqual(EncodingProfile.Kind.convertToMP3.crf(for: 0), 9)
        XCTAssertEqual(EncodingProfile.Kind.convertToFLAC.crf(for: 0), 12)
        XCTAssertEqual(EncodingProfile.Kind.convertToOGG.crf(for: 0), 10)
    }

    func testCRFMapsBestToLowerBound() {
        // fraction 1 = Best → lower bound of range
        XCTAssertEqual(EncodingProfile.Kind.highEfficiency.crf(for: 1), 0)
        XCTAssertEqual(EncodingProfile.Kind.nextGenWeb.crf(for: 1), 0)
        XCTAssertEqual(EncodingProfile.Kind.convertToJPEG.crf(for: 1), 1)
        XCTAssertEqual(EncodingProfile.Kind.convertToHEIC.crf(for: 1), 0)
        XCTAssertEqual(EncodingProfile.Kind.convertToMP3.crf(for: 1), 0)
        XCTAssertEqual(EncodingProfile.Kind.convertToFLAC.crf(for: 1), 0)
        XCTAssertEqual(EncodingProfile.Kind.convertToOGG.crf(for: 1), 0)
    }

    func testCRFClampsOutOfRangeFractions() {
        XCTAssertEqual(EncodingProfile.Kind.highEfficiency.crf(for: -1), 51)
        XCTAssertEqual(EncodingProfile.Kind.highEfficiency.crf(for: 2), 0)
    }

    func testCRFMidpointIsBetweenBounds() {
        let mid = EncodingProfile.Kind.highEfficiency.crf(for: 0.5)
        XCTAssertGreaterThan(mid, 0)
        XCTAssertLessThan(mid, 51)
    }

    func testPNGHasNoQualitySlider() {
        XCTAssertFalse(EncodingProfile.Kind.convertToPNG.hasQualitySlider)
        XCTAssertEqual(EncodingProfile.Kind.convertToPNG.crfRange.lowerBound,
                       EncodingProfile.Kind.convertToPNG.crfRange.upperBound)
    }

    func testExtractAudioHasNoQualitySlider() {
        XCTAssertFalse(EncodingProfile.Kind.extractAudio.hasQualitySlider)
    }

    func testVideoAndImagePresetsHaveSlidersWhereExpected() {
        XCTAssertTrue(EncodingProfile.Kind.highEfficiency.hasQualitySlider)
        XCTAssertTrue(EncodingProfile.Kind.maxCompatibility.hasQualitySlider)
        XCTAssertTrue(EncodingProfile.Kind.nextGenWeb.hasQualitySlider)
        XCTAssertTrue(EncodingProfile.Kind.convertToJPEG.hasQualitySlider)
        XCTAssertTrue(EncodingProfile.Kind.convertToHEIC.hasQualitySlider)
        XCTAssertTrue(EncodingProfile.Kind.convertToMP3.hasQualitySlider)
    }

    func testPresetRoutingEngines() {
        XCTAssertEqual(EncodingProfile.preset(for: .highEfficiency).engine, .hardware)
        XCTAssertEqual(EncodingProfile.preset(for: .maxCompatibility).engine, .hardware)
        XCTAssertEqual(EncodingProfile.preset(for: .nextGenWeb).engine, .ffmpeg)
        XCTAssertEqual(EncodingProfile.preset(for: .extractAudio).engine, .ffmpeg)
        XCTAssertEqual(EncodingProfile.preset(for: .convertToJPEG).engine, .ffmpeg)
    }

    func testOutputExtensions() {
        XCTAssertEqual(EncodingProfile.preset(for: .highEfficiency).outputExtension, "mp4")
        XCTAssertEqual(EncodingProfile.preset(for: .extractAudio).outputExtension, "mp3")
        XCTAssertEqual(EncodingProfile.preset(for: .convertToOGG).outputExtension, "ogg")
        XCTAssertEqual(EncodingProfile.preset(for: .convertToPNG).outputExtension, "png")
    }

    func testMediaTypes() {
        XCTAssertEqual(EncodingProfile.Kind.highEfficiency.mediaType, .video)
        XCTAssertEqual(EncodingProfile.Kind.convertToJPEG.mediaType, .image)
        XCTAssertEqual(EncodingProfile.Kind.convertToMP3.mediaType, .audio)
        XCTAssertEqual(EncodingProfile.Kind.extractAudio.mediaType, .audio)
    }

    func testStripMetadataOnlyIsUniversalWithoutQualitySlider() {
        XCTAssertTrue(EncodingProfile.Kind.stripMetadataOnly.isUniversal)
        XCTAssertTrue(EncodingProfile.Kind.stripMetadataOnly.isStripOnly)
        XCTAssertFalse(EncodingProfile.Kind.stripMetadataOnly.hasQualitySlider)
        XCTAssertEqual(EncodingProfile.preset(for: .stripMetadataOnly).engine, .ffmpeg)
        XCTAssertEqual(EncodingProfile.preset(for: .stripMetadataOnly).outputExtension, "*")
    }

    func testTrimValidation() {
        var profile = EncodingProfile.preset(for: .highEfficiency)
        profile.trimStart = 10
        profile.trimEnd = 0
        XCTAssertTrue(profile.hasValidTrim)

        profile.trimEnd = 20
        XCTAssertTrue(profile.hasValidTrim)

        profile.trimEnd = 5
        XCTAssertFalse(profile.hasValidTrim)
    }

    func testTargetSizeSupport() {
        XCTAssertTrue(EncodingProfile.Kind.nextGenWeb.supportsTargetSize)
        XCTAssertTrue(EncodingProfile.Kind.highEfficiency.supportsTargetSize)
        XCTAssertFalse(EncodingProfile.Kind.convertToGIF.supportsTargetSize)
    }
}
