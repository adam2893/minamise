import XCTest
@testable import Minamise

final class EncodeETATests: XCTestCase {

    func testHalfwayTakesAsLongAsElapsed() {
        let eta = EncodeETA.remaining(elapsed: 10, fraction: 0.5)
        XCTAssertEqual(eta ?? -1, 10, accuracy: 0.001)
    }

    func testScalesWithRemainingFraction() {
        let eta = EncodeETA.remaining(elapsed: 20, fraction: 0.8)
        XCTAssertEqual(eta ?? -1, 5, accuracy: 0.001)
    }

    func testNilBeforeProgressStarts() {
        XCTAssertNil(EncodeETA.remaining(elapsed: 10, fraction: 0))
        XCTAssertNil(EncodeETA.remaining(elapsed: 10, fraction: 0.04))
    }

    func testNilWhenFinishedOrInvalid() {
        XCTAssertNil(EncodeETA.remaining(elapsed: 10, fraction: 1))
        XCTAssertNil(EncodeETA.remaining(elapsed: 10, fraction: 1.2))
        XCTAssertNil(EncodeETA.remaining(elapsed: 0, fraction: 0.5))
    }
}
