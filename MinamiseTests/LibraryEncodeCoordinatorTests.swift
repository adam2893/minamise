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
        XCTAssertTrue(video.stripMetadata)
        XCTAssertNotNil(video.qualityCRF)

        let photo = coordinator.profile(for: candidate(media: .image))
        XCTAssertEqual(photo.id, .convertToHEIC)
        XCTAssertTrue(photo.stripMetadata)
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

    func testResultMustBeSmallerToReplaceOriginal() async throws {
        let folder = FileManager.default.temporaryDirectory
        let source = folder.appendingPathComponent("\(UUID().uuidString).jpg")
        let output = folder.appendingPathComponent("\(UUID().uuidString).heic")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: output)
        }
        try Data(count: 100).write(to: source)

        try Data(count: 50).write(to: output)
        try await LibraryEncodeCoordinator.validate(output: output, against: source, mediaType: .image)

        for size in [0, 100, 200] {
            try Data(count: size).write(to: output)
            do {
                try await LibraryEncodeCoordinator.validate(output: output, against: source, mediaType: .image)
                XCTFail("\(size) bytes must not replace a 100 byte original")
            } catch {}
        }
    }
}
