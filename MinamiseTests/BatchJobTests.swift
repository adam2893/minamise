import XCTest
@testable import Minamise

final class BatchJobTests: XCTestCase {

    private func job(source: Int64, result: Int64?) -> BatchJob {
        BatchJob(
            sourceURL: URL(fileURLWithPath: "/tmp/queue-test.mp4"),
            sourceBytes: source,
            resultBytes: result
        )
    }

    func testSavesShowsPercentage() {
        let job = job(source: 1_000, result: 380)
        XCTAssertTrue(job.isSmaller)
        XCTAssertEqual(job.sizeDeltaDisplay, "−62%")
    }

    func testLargerOutputShowsPlus() {
        let job = job(source: 800, result: 1_000)
        XCTAssertFalse(job.isSmaller)
        XCTAssertEqual(job.sizeDeltaDisplay, "+25%")
    }

    func testNoDeltaUntilResultExists() {
        let job = job(source: 1_000, result: nil)
        XCTAssertNil(job.sizeDeltaDisplay)
        XCTAssertFalse(job.isSmaller)
    }
}
