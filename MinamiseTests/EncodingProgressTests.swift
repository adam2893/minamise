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
}
