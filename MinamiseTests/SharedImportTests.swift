import XCTest
@testable import Minamise

final class SharedImportTests: XCTestCase {

    private func item(_ name: String) -> SharedImport.PendingItem {
        SharedImport.PendingItem(
            fileName: "\(name).mov",
            displayName: name,
            createdAt: Date(timeIntervalSince1970: 1_000)
        )
    }

    func testMultipleItemsEncodeDecode() throws {
        let items = [item("one"), item("two"), item("three")]
        let data = try SharedImport.pendingData(items: items)

        XCTAssertEqual(try SharedImport.pendingItems(from: data), items)
    }

    func testLegacySingleItemDecodes() throws {
        let legacy = item("legacy")
        let data = try JSONEncoder().encode(legacy)

        let decoded = try SharedImport.pendingItems(from: data)
        XCTAssertEqual(decoded, [legacy])
    }

    func testInvalidManifestThrows() {
        XCTAssertThrowsError(try SharedImport.pendingItems(from: Data("not json".utf8)))
    }
}
