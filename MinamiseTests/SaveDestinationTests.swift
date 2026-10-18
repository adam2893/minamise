import XCTest
@testable import Minamise

final class SaveDestinationTests: XCTestCase {

    func testPhotosPolicy() {
        XCTAssertTrue(SaveDestination.automatic.prefersPhotos(sourceIsPhotos: true))
        XCTAssertFalse(SaveDestination.automatic.prefersPhotos(sourceIsPhotos: false))
        XCTAssertTrue(SaveDestination.photos.prefersPhotos(sourceIsPhotos: false))
        XCTAssertFalse(SaveDestination.files.prefersPhotos(sourceIsPhotos: true))
    }

    func testRawValueRoundTrip() {
        for destination in SaveDestination.allCases {
            XCTAssertEqual(SaveDestination(rawValue: destination.rawValue), destination)
        }
    }
}
