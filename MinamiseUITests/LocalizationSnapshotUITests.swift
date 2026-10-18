import XCTest

/// Launches the main screen in every shipped language and attaches a
/// screenshot per locale, so new copy/truncation is reviewable before release.
final class LocalizationSnapshotUITests: XCTestCase {

    private let languages = ["en", "de", "es-ES", "fr-FR", "id", "it", "ja", "ko", "pt-BR", "ru", "th", "tr", "zh-Hans"]

    @MainActor
    func testEveryLocaleRendersMainScreen() {
        for language in languages {
            let app = XCUIApplication()
            app.launchArguments = ["-hasSeenOnboarding", "YES"]
            if language != "en" {
                app.launchArguments += [
                    "-AppleLanguages", "(\(language))",
                    "-AppleLocale", language,
                ]
            }
            app.launch()

            let chooseFiles = app.buttons["chooseFilesButton"].firstMatch
            XCTAssertTrue(
                chooseFiles.waitForExistence(timeout: 10),
                "Main screen did not render for \(language)"
            )

            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "locale-\(language)"
            shot.lifetime = .keepAlways
            add(shot)

            app.terminate()
        }
    }
}
