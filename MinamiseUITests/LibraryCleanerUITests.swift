import XCTest

final class LibraryCleanerUITests: XCTestCase {

    @MainActor
    func testLibraryPhotoEncode() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-hasSeenOnboarding", "YES",
            "-UI_TEST_LIBRARY_TAB",
            "-UI_TEST_LIBRARY_SCAN",
            "-UI_TEST_LIBRARY_PHOTOS_ONLY",
        ]
        app.launch()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowFullAccess = springboard.buttons["Allow Full Access"]
        if allowFullAccess.waitForExistence(timeout: 10) {
            allowFullAccess.tap()
        }

        let summary = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "item")
        ).firstMatch
        let empty = app.staticTexts["No large items found"]

        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, !summary.exists, !empty.exists {
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }

        let scanShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        scanShot.name = "library-scan"
        scanShot.lifetime = .keepAlways
        add(scanShot)

        XCTAssertTrue(summary.exists || empty.exists, "Library scan did not finish")

        if app.buttons["Select All"].exists {
            let photoRow = app.buttons.matching(
                NSPredicate(format: "label CONTAINS %@", "IMG_0001.JPG")
            ).firstMatch
            if photoRow.waitForExistence(timeout: 5) {
                photoRow.tap()
            } else {
                XCTFail("Test photo was not found in the scan")
            }

            let selectionShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            selectionShot.name = "library-selection"
            selectionShot.lifetime = .keepAlways
            add(selectionShot)

            let minamise = app.buttons.matching(
                NSPredicate(format: "label BEGINSWITH %@", "Minamise ")
            ).firstMatch
            XCTAssertTrue(minamise.exists)

            if minamise.exists {
                minamise.tap()

                let result = app.staticTexts.matching(
                    NSPredicate(format: "label CONTAINS[c] %@", "saved")
                ).firstMatch
                let deadline = Date().addingTimeInterval(45)
                while Date() < deadline, !result.exists {
                    RunLoop.current.run(until: Date().addingTimeInterval(1))
                }

                let resultShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                resultShot.name = "library-result"
                resultShot.lifetime = .keepAlways
                add(resultShot)

                XCTAssertTrue(result.exists, "Encoding did not finish")
            }
        }
    }
}
