import XCTest
@testable import Minamise

final class MinamisePresetResolverTests: XCTestCase {

    func testBalancedMapping() throws {
        XCTAssertEqual(try MinamisePresetResolver.kind(for: .balanced, mediaType: .video), .highEfficiency)
        XCTAssertEqual(try MinamisePresetResolver.kind(for: .balanced, mediaType: .image), .convertToHEIC)
        XCTAssertEqual(try MinamisePresetResolver.kind(for: .balanced, mediaType: .audio), .extractAudioAAC)
    }

    func testAudioPresetsAcceptVideo() throws {
        XCTAssertEqual(try MinamisePresetResolver.kind(for: .audioM4A, mediaType: .video), .extractAudioAAC)
        XCTAssertEqual(try MinamisePresetResolver.kind(for: .audioMP3, mediaType: .video), .extractAudio)
    }

    func testMismatchedPresetsThrow() {
        XCTAssertThrowsError(try MinamisePresetResolver.kind(for: .gif, mediaType: .image))
        XCTAssertThrowsError(try MinamisePresetResolver.kind(for: .jpeg, mediaType: .video))
        XCTAssertThrowsError(try MinamisePresetResolver.kind(for: .audioM4A, mediaType: .image))
    }

    func testSmallestUsesLowerQuality() throws {
        let balanced = try MinamisePresetResolver.profile(
            for: .balanced,
            mediaType: .video,
            stripMetadata: false
        )
        let smallest = try MinamisePresetResolver.profile(
            for: .smallest,
            mediaType: .video,
            stripMetadata: false
        )
        XCTAssertGreaterThan(smallest.qualityCRF ?? 0, balanced.qualityCRF ?? 0)
    }

    func testStripOnlyForcesMetadataStrip() throws {
        let profile = try MinamisePresetResolver.profile(
            for: .stripOnly,
            mediaType: .image,
            stripMetadata: false
        )
        XCTAssertEqual(profile.id, .stripMetadataOnly)
        XCTAssertTrue(profile.stripMetadata)
    }
}
