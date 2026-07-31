import XCTest
@testable import Minamise

final class EncodingProgressTests: XCTestCase {

    func testFactoriesSetPhase() {
        XCTAssertEqual(EncodingProgress.running(fraction: 0.5).phase, .running)
        XCTAssertEqual(EncodingProgress.succeeded().phase, .succeeded)
        XCTAssertEqual(EncodingProgress.cancelled().phase, .cancelled)
        XCTAssertEqual(EncodingProgress.failed("boom").phase, .failed)
    }

    func testFailedPrefixesError() {
        let p = EncodingProgress.failed("disk full")
        XCTAssertEqual(p.message, "Error: disk full")
        // Already-prefixed messages are not double-prefixed.
        let p2 = EncodingProgress.failed("Error: already")
        XCTAssertEqual(p2.message, "Error: already")
    }

    func testIdleIsRunningAtZero() {
        XCTAssertEqual(EncodingProgress.idle.phase, .running)
        XCTAssertEqual(EncodingProgress.idle.fraction, 0)
    }

    func testEncodingResultMakeMissingFile() {
        let url = URL(fileURLWithPath: "/tmp/minamise-does-not-exist-\(UUID().uuidString).mp4")
        XCTAssertNil(EncodingResult.make(outputURL: url))
    }

    func testEncodingResultMakeExistingFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("minamise-test-\(UUID().uuidString).bin")
        let data = Data("hello".utf8)
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let result = EncodingResult.make(outputURL: url, durationSeconds: 1.5)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.bytesWritten, Int64(data.count))
        XCTAssertEqual(result?.durationSeconds, 1.5)
        XCTAssertEqual(result?.outputURL, url)
    }
}
