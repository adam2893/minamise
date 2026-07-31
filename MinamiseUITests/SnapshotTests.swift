import XCTest

/// UI tests driven by fastlane snapshot.
///
/// Run from the project root:
///   `fastlane screenshots`
/// or:
///   `fastlane snapshot`
///
/// Do **not** rely on running these tests alone in Xcode for App Store images —
/// snapshot renames/organises screenshots only when invoked via fastlane.
@MainActor
final class SnapshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Screens

    /// Main compressor form (onboarding skipped, demo savings seeded).
    func test01MainScreen() throws {
        let app = launchApp()
        assertMainVisible(app)
        snapshot("01Main")
    }

    /// First-launch onboarding sheet.
    func test02Onboarding() throws {
        let app = launchApp(extraArguments: ["-UI_TEST_ONBOARDING"])
        let getStarted = app.buttons["Get Started"]
        XCTAssertTrue(getStarted.waitForExistence(timeout: 12), "Onboarding Get Started missing")
        snapshot("02Onboarding")
    }

    /// About / legal / diagnostics.
    func test03About() throws {
        let app = launchApp()
        assertMainVisible(app)

        let about = app.buttons["About Minamise"]
        XCTAssertTrue(about.waitForExistence(timeout: 8))
        about.tap()

        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 8))
        // Let the form settle.
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        snapshot("03About")
    }

    /// Profile picker open (shows HEVC / H.264 / tools).
    func test04ProfilePicker() throws {
        let app = launchApp()
        assertMainVisible(app)

        // SwiftUI Picker in a Form often exposes as a button with the current value.
        let profile = app.buttons["High Efficiency"]
            .firstMatch
        if profile.waitForExistence(timeout: 6) {
            profile.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            snapshot("04ProfilePicker")
        } else {
            // Fallback: still capture main if picker chrome differs by iOS version.
            snapshot("04ProfilePicker")
        }
    }

    /// Destination presets section scrolled into view.
    func test05Destination() throws {
        let app = launchApp()
        assertMainVisible(app)

        let destinationHeader = app.staticTexts["Destination"]
        if destinationHeader.waitForExistence(timeout: 6) {
            destinationHeader.swipeUp()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        snapshot("05Destination")
    }

    // MARK: - Helpers

    private func launchApp(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        setupSnapshot(app)
        app.launchArguments += extraArguments
        app.launch()
        return app
    }

    private func assertMainVisible(_ app: XCUIApplication) {
        // Navigation title or source section should appear once onboarding is gone.
        let nav = app.navigationBars["Minamise"]
        let source = app.staticTexts["Source Media"]
        let appeared = nav.waitForExistence(timeout: 12) || source.waitForExistence(timeout: 2)
        XCTAssertTrue(appeared, "Main Minamise UI did not appear")
    }
}
