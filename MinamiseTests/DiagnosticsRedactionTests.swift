import XCTest
@testable import Minamise

final class DiagnosticsRedactionTests: XCTestCase {

    func testRedactsUUIDs() {
        let redacted = Diagnostics.redact("id 123E4567-E89B-12D3-A456-426614174000 failed")
        XCTAssertFalse(redacted.contains("123E4567"))
        XCTAssertTrue(redacted.contains("<UUID>"))
    }

    func testRedactsAppContainer() {
        let text = "/var/mobile/Containers/Data/Application/123E4567-E89B-12D3-A456-426614174000/tmp/clip.mov"
        let redacted = Diagnostics.redact(text)
        XCTAssertTrue(redacted.contains("<AppContainer>"))
        XCTAssertFalse(redacted.contains("123E4567"))
    }

    func testRedactsHomeDirectory() {
        let redacted = Diagnostics.redact("/Users/adam/Movies/clip.mov")
        XCTAssertTrue(redacted.contains("<Home>"))
        XCTAssertFalse(redacted.contains("/Users/adam"))
    }

    func testKeepsExtensionForAbsolutePaths() {
        let redacted = Diagnostics.redact("/private/var/mobile/tmp/clip.mov")
        XCTAssertTrue(redacted.contains("<file>.mov"), redacted)
    }

    func testTruncatesLongMessages() {
        let redacted = Diagnostics.redact(String(repeating: "a", count: 5_000))
        XCTAssertLessThanOrEqual(redacted.count, 4_020)
        XCTAssertTrue(redacted.hasSuffix("…[truncated]"))
    }
}
