import XCTest

/// Captures the screens used in the App Store listing, showing real results.
/// Skipped unless the media and output folders are given; see
/// `fastlane/store_screenshots/README.md`.
@MainActor
final class StoreScreenshotTests: XCTestCase {

    private var media = ""
    private var output = ""

    override func setUp() async throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        guard let media = environment["DEMO_MEDIA"], let output = environment["SHOT_DIR"] else {
            throw XCTSkip("DEMO_MEDIA and SHOT_DIR are not set")
        }
        self.media = media
        self.output = output
    }

    func test1Videos() throws {
        let app = launch(files: ["VID_301.mov", "VID_302.mov", "VID_303.mov"])
        start(app)
        let done = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Batch complete")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 900))
        try capture("1-videos")
    }

    func test2Library() throws {
        let app = launch(arguments: ["-UI_TEST_LIBRARY_TAB", "-UI_TEST_LIBRARY_SCAN"])
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Full Access"]
        if allow.waitForExistence(timeout: 8) { allow.tap() }
        XCTAssertTrue(app.buttons["Select All"].waitForExistence(timeout: 30))
        for name in ["VID_303", "VID_302", "VID_301"] {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.tap()
        }
        try capture("2-library")
    }

    func test3Compare() throws {
        let app = launch(files: ["IMG_201.jpg"])
        start(app)
        // The save dialog has its own Cancel, but so does a running encode.
        let saving = app.staticTexts["Choose where to save…"]
        XCTAssertTrue(saving.waitForExistence(timeout: 30))
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.waitForExistence(timeout: 20) { cancel.tap() }
        let compare = app.buttons["Compare before / after"].firstMatch
        for _ in 0..<6 where !compare.isHittable { app.swipeUp() }
        compare.tap()
        XCTAssertTrue(app.navigationBars["Before / After"].waitForExistence(timeout: 8))
        try capture("3-compare", settle: 7)
    }

    func test4Formats() throws {
        let app = launch()
        let profile = app.buttons["Profile, High Efficiency"].exists
            ? app.buttons["Profile, High Efficiency"] : app.buttons["High Efficiency"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        profile.tap()
        try capture("4-formats")
    }

    func test5Privacy() throws {
        let app = launch(files: ["IMG_202.jpg", "IMG_203.jpg", "IMG_204.jpg"])
        let profile = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "HEIC")).firstMatch
        XCTAssertTrue(app.buttons["startMinamiseButton"].waitForExistence(timeout: 15))
        for _ in 0..<4 where !profile.isHittable { app.swipeUp(velocity: .slow) }
        profile.tap()
        app.buttons["Strip Metadata Only"].firstMatch.tap()
        try capture("5-privacy")
    }

    private func launch(arguments: [String] = [], files: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-hasSeenOnboarding", "YES", "-hasSeenBeforeAfterHint", "YES"] + arguments
        if !files.isEmpty {
            app.launchArguments.append("-UI_TEST_DEMO_JOB")
            app.launchEnvironment["UI_TEST_DEMO_FILES"] = files.map { "\(media)/\($0)" }.joined(separator: ",")
        }
        app.launch()
        return app
    }

    private func start(_ app: XCUIApplication) {
        let button = app.buttons["startMinamiseButton"]
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
    }

    private func capture(_ name: String, settle: Double = 1.5) throws {
        RunLoop.current.run(until: Date().addingTimeInterval(settle))
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(output)/\(name).png"))
    }
}
