import XCTest
import CoreGraphics
@testable import Minamise

final class SizeEstimateTests: XCTestCase {

    func testHEVCIsAboutHalfSize() {
        let estimate = MediaImporter.estimateSize(
            currentBytes: 1_000_000,
            currentURL: nil,
            profile: EncodingProfile.preset(for: .highEfficiency),
            durationSeconds: 10
        )
        XCTAssertEqual(estimate?.estimatedBytes, 500_000)
        XCTAssertEqual(estimate?.savingsPercent, 50)
    }

    func testWAVEstimatesLarger() {
        let estimate = MediaImporter.estimateSize(
            currentBytes: 1_000_000,
            currentURL: nil,
            profile: EncodingProfile.preset(for: .extractAudioWAV),
            durationSeconds: 10
        )
        XCTAssertNotNil(estimate)
        XCTAssertLessThan(estimate!.savingsPercent, 0)
        XCTAssertGreaterThan(estimate!.estimatedBytes, 1_000_000)
    }

    func testStripOnlyIsNearOriginal() {
        let estimate = MediaImporter.estimateSize(
            currentBytes: 1_000_000,
            currentURL: nil,
            profile: EncodingProfile.preset(for: .stripMetadataOnly),
            durationSeconds: 10
        )
        XCTAssertEqual(estimate?.savingsPercent, 2)
    }

    func testGIFEstimateAccountsForExpansion() {
        let profile = EncodingProfile.preset(for: .convertToGIF)
        let estimate = MediaImporter.estimateSize(
            currentBytes: 4_300_000,
            currentURL: nil,
            profile: profile,
            durationSeconds: 20,
            sourcePixelSize: CGSize(width: 1080, height: 1920)
        )
        XCTAssertNotNil(estimate)
        XCTAssertGreaterThan(estimate!.estimatedBytes, 100_000_000)
        XCTAssertLessThan(estimate!.savingsPercent, -100)
        XCTAssertEqual(estimate!.savingsDisplay, "Several times larger than the source")
    }

    func testGIFEstimateWithoutDurationIsNil() {
        let estimate = MediaImporter.estimateSize(
            currentBytes: 4_300_000,
            currentURL: nil,
            profile: EncodingProfile.preset(for: .convertToGIF),
            durationSeconds: nil,
            sourcePixelSize: nil
        )
        XCTAssertNil(estimate)
    }

    func testGIFEstimateUsesTrimWindow() {
        var profile = EncodingProfile.preset(for: .convertToGIF)
        profile.trimStart = 2
        profile.trimEnd = 4
        let estimate = MediaImporter.estimateSize(
            currentBytes: 4_300_000,
            currentURL: nil,
            profile: profile,
            durationSeconds: 100,
            sourcePixelSize: CGSize(width: 1920, height: 1080)
        )
        XCTAssertNotNil(estimate)
        XCTAssertLessThan(estimate!.estimatedBytes, 100_000_000)
    }

    func testHigherQualityIncreasesEstimate() {
        var profile = EncodingProfile.preset(for: .highEfficiency)
        profile.qualityCRF = 0  // Best quality -> 0.75 of the source
        let estimate = MediaImporter.estimateSize(
            currentBytes: 1_000_000,
            currentURL: nil,
            profile: profile,
            durationSeconds: 10
        )
        XCTAssertEqual(estimate?.savingsPercent, 25)
    }

    func testLowBitrateVideoIsNotEstimatedLarger() {
        var profile = EncodingProfile.preset(for: .highEfficiency)
        profile.qualityCRF = 26
        let estimate = MediaImporter.estimateSize(
            currentBytes: 3_700_000,
            currentURL: nil,
            profile: profile,
            durationSeconds: 30,
            sourcePixelSize: CGSize(width: 1280, height: 720)
        )
        XCTAssertGreaterThan(estimate!.savingsPercent, 0)
    }
}
