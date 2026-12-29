import XCTest
@testable import Minamise

final class LibraryHeuristicsTests: XCTestCase {

    private func video(
        bytes: Int64,
        duration: Double,
        codec: String? = "avc1",
        cinematic: Bool = false,
        highFrameRate: Bool = false,
        timelapse: Bool = false
    ) -> LibraryAssetSnapshot {
        LibraryAssetSnapshot(
            mediaType: .video,
            fileSize: bytes,
            duration: duration,
            codecHint: codec,
            isCinematic: cinematic,
            isHighFrameRate: highFrameRate,
            isTimelapse: timelapse
        )
    }

    private func photo(
        bytes: Int64,
        raw: Bool = false,
        live: Bool = false,
        screenshot: Bool = false,
        uti: String = "public.jpeg"
    ) -> LibraryAssetSnapshot {
        LibraryAssetSnapshot(
            mediaType: .image,
            fileSize: bytes,
            uniformTypeIdentifier: uti,
            isScreenshot: screenshot,
            isRAW: raw,
            isLivePhoto: live
        )
    }

    private func candidate(
        _ id: String,
        bytes: Int64,
        created: TimeInterval?
    ) -> LibraryCandidate {
        let snapshot = LibraryAssetSnapshot(
            mediaType: .video, fileSize: bytes, duration: 30
        )
        return LibraryCandidate(
            assetIdentifier: id,
            displayName: nil,
            pixelWidth: 1920,
            pixelHeight: 1080,
            creationDate: created.map(Date.init(timeIntervalSince1970:)),
            snapshot: snapshot
        )
    }

    func testLargeH264VideoIsCandidate() {
        XCTAssertTrue(
            LibraryHeuristics.isVideoCandidate(video(bytes: 100_000_000, duration: 30), settings: .init())
        )
    }

    func testShortVideoIsSkipped() {
        XCTAssertFalse(
            LibraryHeuristics.isVideoCandidate(video(bytes: 100_000_000, duration: 2), settings: .init())
        )
    }

    func testEfficientHEVCIsSkipped() {
        let settings = LibraryScanSettings()
        // 40 MB over 120 s = 2.7 Mbps, under the efficient HEVC threshold.
        XCTAssertFalse(
            LibraryHeuristics.isVideoCandidate(
                video(bytes: 40_000_000, duration: 120, codec: "hvc1"),
                settings: settings
            )
        )
    }

    func testProbedCodecIsRecognised() {
        XCTAssertEqual(PhotoLibraryProbe.fourCC(HDRDetector.fourCC("hvc1")), "hvc1")
    }

    func testSpecialVideoSubtypesAreSkipped() {
        let settings = LibraryScanSettings()
        XCTAssertFalse(LibraryHeuristics.isVideoCandidate(
            video(bytes: 100_000_000, duration: 30, cinematic: true), settings: settings))
        XCTAssertFalse(LibraryHeuristics.isVideoCandidate(
            video(bytes: 100_000_000, duration: 30, highFrameRate: true), settings: settings))
        XCTAssertFalse(LibraryHeuristics.isVideoCandidate(
            video(bytes: 100_000_000, duration: 30, timelapse: true), settings: settings))
    }

    func testPhotoThresholdsAndOptIns() {
        let settings = LibraryScanSettings()
        XCTAssertTrue(LibraryHeuristics.isPhotoCandidate(photo(bytes: 5_000_000), settings: settings))
        XCTAssertFalse(LibraryHeuristics.isPhotoCandidate(photo(bytes: 1_000_000), settings: settings))
        XCTAssertFalse(LibraryHeuristics.isPhotoCandidate(photo(bytes: 50_000_000, raw: true), settings: settings))
        XCTAssertFalse(LibraryHeuristics.isPhotoCandidate(photo(bytes: 5_000_000, live: true), settings: settings))
        var noScreenshots = settings
        noScreenshots.includeScreenshots = false
        XCTAssertFalse(LibraryHeuristics.isPhotoCandidate(photo(bytes: 5_000_000, screenshot: true), settings: noScreenshots))

        var optIn = settings
        optIn.includeRAW = true
        optIn.includeLivePhotos = true
        optIn.includeScreenshots = true
        XCTAssertTrue(LibraryHeuristics.isPhotoCandidate(photo(bytes: 50_000_000, raw: true), settings: optIn))
        XCTAssertTrue(LibraryHeuristics.isPhotoCandidate(photo(bytes: 5_000_000, live: true), settings: optIn))
        XCTAssertTrue(LibraryHeuristics.isPhotoCandidate(photo(bytes: 5_000_000, screenshot: true), settings: optIn))
    }

    func testSavingsBands() {
        let h264 = candidate("a", bytes: 100_000_000, created: nil)
        XCTAssertEqual(h264.estimatedSavingsFraction, 0.25...0.55)
        XCTAssertEqual(h264.estimatedSavedBytes.lowerBound, 25_000_000)

        let hevcSnapshot = LibraryAssetSnapshot(
            mediaType: .video, fileSize: 100_000_000, duration: 30, codecHint: "hvc1"
        )
        let hevc = LibraryCandidate(
            assetIdentifier: "b", displayName: nil, pixelWidth: 0, pixelHeight: 0,
            creationDate: nil, snapshot: hevcSnapshot
        )
        XCTAssertEqual(hevc.estimatedSavingsFraction, 0.0...0.10)

        let jpegSnapshot = LibraryAssetSnapshot(
            mediaType: .image, fileSize: 10_000_000, uniformTypeIdentifier: "public.jpeg"
        )
        let jpeg = LibraryCandidate(
            assetIdentifier: "c", displayName: nil, pixelWidth: 0, pixelHeight: 0,
            creationDate: nil, snapshot: jpegSnapshot
        )
        XCTAssertEqual(jpeg.estimatedSavingsFraction, 0.30...0.50)
    }

    func testSortOrders() {
        let items = [
            candidate("a", bytes: 10, created: 100),
            candidate("b", bytes: 30, created: 300),
            candidate("c", bytes: 20, created: 200),
        ]
        XCTAssertEqual(LibraryHeuristics.sorted(items, by: .largest).map(\.id), ["b", "c", "a"])
        XCTAssertEqual(LibraryHeuristics.sorted(items, by: .oldest).map(\.id), ["a", "c", "b"])
        XCTAssertEqual(LibraryHeuristics.sorted(items, by: .newest).map(\.id), ["b", "c", "a"])
    }

    func testSettingsBytes() {
        let settings = LibraryScanSettings()
        XCTAssertEqual(settings.minVideoBytes, 50_000_000)
        XCTAssertEqual(settings.minPhotoBytes, 3_000_000)
        XCTAssertEqual(settings.candidateLimit, 100)
    }

    func testICloudSizeEstimatesAndCautiousSavings() {
        let minute = LibraryHeuristics.estimatedBytes(
            mediaType: .video, pixels: 1920 * 1080, duration: 60, uniformTypeIdentifier: nil, isRAW: false
        )
        XCTAssertEqual(minute, 60_000_000)
        let heic = LibraryHeuristics.estimatedBytes(
            mediaType: .image, pixels: 12_000_000, duration: 0, uniformTypeIdentifier: "public.heic", isRAW: false
        )
        XCTAssertEqual(heic, 1_800_000)

        let video = LibraryCandidate(
            assetIdentifier: "cloud", displayName: nil, pixelWidth: 1920, pixelHeight: 1080, creationDate: nil,
            snapshot: LibraryAssetSnapshot(mediaType: .video, fileSize: minute, duration: 60, isInICloud: true)
        )
        XCTAssertEqual(video.estimatedSavedBytes.lowerBound, 0, "the codec is unknown, so nothing is promised")
    }
}
