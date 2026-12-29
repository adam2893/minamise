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

    private func tempFile(_ name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        return url
    }

    private func importAndWait(_ url: URL, into viewModel: MinamiseViewModel) async throws {
        let count = viewModel.jobs.count
        viewModel.handleImportedURLs([url])
        for _ in 0..<200 where viewModel.jobs.count == count {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(viewModel.jobs.count, count + 1)
    }

    func testSingleFileOptionsResetWhenQueueChanges() async throws {
        let viewModel = MinamiseViewModel()
        try await importAndWait(try tempFile("a.mp4"), into: viewModel)
        viewModel.trimStart = 5
        viewModel.multiOutputKinds = [.highEfficiency]

        try await importAndWait(try tempFile("b.mp4"), into: viewModel)
        XCTAssertEqual(viewModel.trimStart, 0)
        XCTAssertTrue(viewModel.multiOutputKinds.isEmpty)
    }

    func testHiddenOptionsDoNotReachStripOnly() {
        let viewModel = MinamiseViewModel()
        viewModel.trimStart = 5
        viewModel.targetFileSizeMB = 10
        viewModel.profileKind = .stripMetadataOnly
        XCTAssertFalse(viewModel.selectedProfile.isTrimmed)
        XCTAssertEqual(viewModel.selectedProfile.targetFileSizeBytes, 0)
    }

    func testDiscordSetsTargetSizeAndLeavingClearsIt() {
        let viewModel = MinamiseViewModel()
        viewModel.applyDestination(.discord)
        XCTAssertEqual(viewModel.targetFileSizeMB, 20)
        viewModel.applyDestination(.general)
        XCTAssertEqual(viewModel.targetFileSizeMB, 0)
    }

    func testScreenshotNameSelectsJPEG() async throws {
        let viewModel = MinamiseViewModel()
        try await importAndWait(try tempFile("Screenshot 1.png"), into: viewModel)
        XCTAssertEqual(viewModel.profileKind, .convertToJPEG)
    }

    private func waitUntilIdle(_ viewModel: MinamiseViewModel) async throws {
        for _ in 0..<500 where viewModel.isEncoding {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(viewModel.isEncoding)
    }

    func testQueueStaysLockedUntilCancelledRunEnds() async throws {
        let viewModel = MinamiseViewModel()
        viewModel.jobs = [
            BatchJob(sourceURL: try tempFile("a.jpg")),
            BatchJob(sourceURL: try tempFile("b.jpg")),
        ]
        viewModel.profileKind = .convertToHEIC
        viewModel.startEncoding()
        XCTAssertTrue(viewModel.isEncoding)
        for _ in 0..<3 { await Task.yield() }

        viewModel.cancelEncoding()
        viewModel.clearJobs()
        XCTAssertFalse(viewModel.canStart)
        XCTAssertEqual(viewModel.jobs.count, 2)

        try await waitUntilIdle(viewModel)
        XCTAssertEqual(viewModel.progress.phase, .cancelled)
        XCTAssertTrue(viewModel.canStart)
        viewModel.clearJobs()
        XCTAssertTrue(viewModel.jobs.isEmpty)
    }

    func testBatchReportsFailedPhotosSave() async throws {
        let saved = UserDefaults.standard.string(forKey: SaveDestination.storageKey)
        defer { UserDefaults.standard.set(saved, forKey: SaveDestination.storageKey) }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image {
            $0.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        let viewModel = MinamiseViewModel()
        viewModel.saveDestination = .photos
        viewModel.photosSaver = { _ in "no space" }
        for name in ["a.jpg", "b.jpg"] {
            let url = try tempFile(name)
            try XCTUnwrap(image.jpegData(compressionQuality: 0.9)).write(to: url)
            viewModel.jobs.append(BatchJob(sourceURL: url))
        }
        viewModel.profileKind = .convertToHEIC
        viewModel.startEncoding()
        try await waitUntilIdle(viewModel)

        XCTAssertEqual(viewModel.errorMessage, "no space")
        for job in viewModel.jobs {
            XCTAssertEqual(job.errorMessage, "no space")
            let result = try XCTUnwrap(job.resultURL, "result must stay available")
            XCTAssertTrue(FileManager.default.fileExists(atPath: result.path))
            try? FileManager.default.removeItem(at: result)
        }
    }

    func testStartIsRefusedWithoutFreeSpace() throws {
        let viewModel = MinamiseViewModel()
        viewModel.jobs = [BatchJob(sourceURL: try tempFile("a.jpg"))]
        viewModel.availableBytes = { 50_000_000 }
        viewModel.startEncoding()
        XCTAssertFalse(viewModel.isEncoding)
        XCTAssertNotNil(viewModel.errorMessage)

        XCTAssertNotNil(MediaImporter.spaceError(needed: 1_000_000_000, available: 1_050_000_000))
        XCTAssertNil(MediaImporter.spaceError(needed: 1_000_000_000, available: 1_200_000_000))
        XCTAssertNil(MediaImporter.spaceError(needed: 1_000_000_000, available: nil))
    }

    func testBatchDropsCopiesThatReachedPhotos() async throws {
        let saved = UserDefaults.standard.string(forKey: SaveDestination.storageKey)
        defer { UserDefaults.standard.set(saved, forKey: SaveDestination.storageKey) }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image {
            $0.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        let viewModel = MinamiseViewModel()
        viewModel.saveDestination = .photos
        var outputs: [URL] = []
        viewModel.photosSaver = { outputs.append($0); return nil }
        for name in ["a.jpg", "b.jpg"] {
            let url = try tempFile(name)
            try XCTUnwrap(image.jpegData(compressionQuality: 0.9)).write(to: url)
            viewModel.jobs.append(BatchJob(sourceURL: url))
        }
        viewModel.profileKind = .convertToHEIC
        viewModel.startEncoding()
        try await waitUntilIdle(viewModel)

        XCTAssertEqual(outputs.count, 2)
        for url in outputs { XCTAssertFalse(FileManager.default.fileExists(atPath: url.path)) }
        XCTAssertTrue(viewModel.jobs.allSatisfy { $0.status == .succeeded && $0.resultURL == nil })
    }

    func testClearingDeletesOnlyTheImportedCopy() async throws {
        let original = try tempFile("a.mp4")
        let viewModel = MinamiseViewModel()
        try await importAndWait(original, into: viewModel)
        let staged = try XCTUnwrap(viewModel.jobs.first?.sourceURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: staged.path))

        viewModel.clearJobs()
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
        MediaImporter.discardStagedInput(original)
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
    }

    func testSingleResultGetsTheDetailedSection() throws {
        let viewModel = MinamiseViewModel()
        let url = try tempFile("a.jpg")
        let job = BatchJob(sourceURL: url, status: .succeeded, resultURL: url)
        viewModel.jobs = [job]
        XCTAssertFalse(viewModel.showsResultsList)
        XCTAssertNotNil(viewModel.resultURL)
        viewModel.jobs.append(BatchJob(sourceURL: url, status: .succeeded, resultURL: url))
        XCTAssertTrue(viewModel.showsResultsList)
    }

    func testISO6709Parsing() throws {
        let bangkok = try XCTUnwrap(MinamiseViewModel.coordinate(iso6709: "+13.7563+100.5018+004.000/"))
        XCTAssertEqual(bangkok.coordinate.latitude, 13.7563, accuracy: 0.0001)
        XCTAssertEqual(bangkok.coordinate.longitude, 100.5018, accuracy: 0.0001)
        let sydney = try XCTUnwrap(MinamiseViewModel.coordinate(iso6709: "-33.8688+151.2093/"))
        XCTAssertEqual(sydney.coordinate.latitude, -33.8688, accuracy: 0.0001)
        XCTAssertNil(MinamiseViewModel.coordinate(iso6709: "nowhere"))
        XCTAssertNil(MinamiseViewModel.coordinate(iso6709: "+99.0+100.0/"))
    }

    func testCleanupKeepsFreshImportOfAnOldFile() async throws {
        let old = try tempFile("old.mp4")
        try FileManager.default.setAttributes(
            [.creationDate: Date(timeIntervalSince1970: 1_500_000_000)],
            ofItemAtPath: old.path
        )
        let staged = try await MediaImporter.stage(old)
        defer { try? FileManager.default.removeItem(at: staged) }
        MediaImporter.cleanupStaleFiles()
        XCTAssertTrue(FileManager.default.fileExists(atPath: staged.path))
    }
}
