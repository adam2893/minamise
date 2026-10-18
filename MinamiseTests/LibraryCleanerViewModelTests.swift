import XCTest
import Photos
@testable import Minamise

@MainActor
final class LibraryCleanerViewModelTests: XCTestCase {

    private struct StubAuthorizer: LibraryAuthorizing {
        var status: PHAuthorizationStatus
        func request() async -> PHAuthorizationStatus { status }
    }

    private struct StubScanner: LibraryScanning {
        var result: LibraryScanResult
        var shouldFail = false

        func scan(settings: LibraryScanSettings) async throws -> LibraryScanResult {
            if shouldFail { throw TestError.failed }
            return result
        }
    }

    private enum TestError: Error {
        case failed
    }

    private func makeCandidate(id: String, bytes: Int64) -> LibraryCandidate {
        LibraryCandidate(
            assetIdentifier: id,
            displayName: "\(id).mov",
            pixelWidth: 1920,
            pixelHeight: 1080,
            creationDate: Date(timeIntervalSince1970: 1_000),
            snapshot: LibraryAssetSnapshot(
                mediaType: .video,
                fileSize: bytes,
                duration: 30
            )
        )
    }

    private func makeScanner() -> StubScanner {
        let candidates = [
            makeCandidate(id: "asset-1", bytes: 10_000_000),
            makeCandidate(id: "asset-2", bytes: 20_000_000),
        ]
        return StubScanner(
            result: LibraryScanResult(
                candidates: candidates,
                scannedCount: 10,
                totalBytes: 30_000_000,
                estimatedSavings: LibraryHeuristics.totalEstimatedSavings(candidates)
            )
        )
    }

    func testScanPopulatesCandidatesWithoutSelection() async {
        let viewModel = LibraryCleanerViewModel(
            scanner: makeScanner(),
            authorizer: StubAuthorizer(status: .authorized)
        )

        await viewModel.scan()

        XCTAssertEqual(viewModel.candidates.count, 2)
        XCTAssertEqual(viewModel.scannedCount, 10)
        XCTAssertTrue(viewModel.selectedIDs.isEmpty)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertTrue(viewModel.canScan)
    }

    func testScanRecordsCompletionDate() async {
        let viewModel = LibraryCleanerViewModel(
            scanner: makeScanner(),
            authorizer: StubAuthorizer(status: .authorized)
        )
        XCTAssertNil(viewModel.lastScanDate)

        await viewModel.scan()

        XCTAssertNotNil(viewModel.lastScanDate)
    }

    func testSelectionTotals() async {
        let viewModel = LibraryCleanerViewModel(
            scanner: makeScanner(),
            authorizer: StubAuthorizer(status: .authorized)
        )
        await viewModel.scan()

        viewModel.selectAll()
        XCTAssertTrue(viewModel.allSelected)
        XCTAssertEqual(viewModel.selectedBytes, 30_000_000)
        XCTAssertGreaterThan(viewModel.selectedSavings.lowerBound, 0)

        viewModel.toggle(viewModel.candidates[0])
        XCTAssertEqual(viewModel.selectedBytes, 20_000_000)

        viewModel.deselectAll()
        XCTAssertTrue(viewModel.selectedIDs.isEmpty)
        XCTAssertEqual(viewModel.selectedBytes, 0)
    }

    func testDeniedAccessBlocksScan() async {
        let viewModel = LibraryCleanerViewModel(
            scanner: makeScanner(),
            authorizer: StubAuthorizer(status: .denied)
        )

        await viewModel.scan()

        XCTAssertTrue(viewModel.isDenied)
        XCTAssertFalse(viewModel.canScan)
        XCTAssertNotNil(viewModel.errorMessage)
        XCTAssertTrue(viewModel.candidates.isEmpty)
    }

    func testRequestAccessScansWhenGranted() async {
        let viewModel = LibraryCleanerViewModel(
            scanner: makeScanner(),
            authorizer: StubAuthorizer(status: .authorized)
        )

        await viewModel.requestAccess()

        XCTAssertEqual(viewModel.candidates.count, 2)
        XCTAssertEqual(viewModel.authStatus, .authorized)
    }

    func testScannerFailureIsReported() async {
        let scanner = StubScanner(
            result: LibraryScanResult(
                candidates: [],
                scannedCount: 0,
                totalBytes: 0,
                estimatedSavings: 0...0
            ),
            shouldFail: true
        )
        let viewModel = LibraryCleanerViewModel(
            scanner: scanner,
            authorizer: StubAuthorizer(status: .authorized)
        )

        await viewModel.scan()

        XCTAssertNotNil(viewModel.errorMessage)
        XCTAssertFalse(viewModel.isScanning)
        XCTAssertTrue(viewModel.candidates.isEmpty)
        XCTAssertNil(viewModel.lastScanDate)
    }
}
