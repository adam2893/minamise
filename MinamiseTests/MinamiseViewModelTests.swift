import XCTest
@testable import Minamise

@MainActor
final class MinamiseViewModelTests: XCTestCase {

    func testCanStartRejectsCrossedTrim() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("vm-test-\(UUID().uuidString).mp4")
        try Data("x".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let viewModel = MinamiseViewModel()
        viewModel.jobs = [BatchJob(sourceURL: url)]
        XCTAssertTrue(viewModel.canStart)

        viewModel.trimStart = 10
        viewModel.trimEnd = 5
        XCTAssertFalse(viewModel.canStart)
    }
}
