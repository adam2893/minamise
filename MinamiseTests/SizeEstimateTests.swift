import XCTest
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
}
