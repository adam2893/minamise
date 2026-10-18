import XCTest
@testable import Minamise

final class SavingsTrackerTests: XCTestCase {

    override func setUp() {
        super.setUp()
        SavingsTracker.reset()
    }

    override func tearDown() {
        SavingsTracker.reset()
        super.tearDown()
    }

    func testZeroSavingsDisplay() {
        XCTAssertEqual(SavingsTracker.savedDisplay, "0 KB")
    }

    func testRecordAccumulates() {
        SavingsTracker.record(inputBytes: 1_000, outputBytes: 600)
        XCTAssertEqual(SavingsTracker.totalSavedBytes, 400)
        XCTAssertEqual(SavingsTracker.totalFiles, 1)
        XCTAssertEqual(SavingsTracker.totalInputBytes, 1_000)
    }

    func testLargerOutputDoesNotSubtractSavings() {
        SavingsTracker.record(inputBytes: 500, outputBytes: 900)
        XCTAssertEqual(SavingsTracker.totalSavedBytes, 0)
        XCTAssertEqual(SavingsTracker.totalFiles, 1)
    }
}
