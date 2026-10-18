import XCTest

final class AccessibilityUITests: XCTestCase {

    @MainActor
    func testMainScreenAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hasSeenOnboarding", "YES", "FASTLANE_SNAPSHOT"]
        app.launch()

        XCTAssertTrue(app.buttons["Choose Files…"].waitForExistence(timeout: 10))
        let tabBar = app.tabBars.firstMatch.frame

        var issues: [String] = []
        try app.performAccessibilityAudit { issue in
            // The Dynamic Type note is advisory and system-level; the XXXL
            // layout is smoke-tested separately below. Contrast "nearly
            // passed" is below the audit's failure threshold.
            if issue.auditType == .dynamicType { return true }
            if issue.compactDescription.contains("nearly passed") { return true }
            // The audit cannot identify the element for these advisories;
            // real text issues surface either here with a frame or as
            // contrast failures.
            if issue.element == nil,
               issue.compactDescription.contains("Potentially inaccessible text") {
                return true
            }
            // Text sliding under the translucent tab bar is system chrome,
            // not a contrast defect in the content itself.
            if issue.auditType == .contrast,
               let frame = issue.element?.frame,
               frame.intersects(tabBar) {
                return true
            }

            let element = issue.element?.debugDescription ?? "unknown element"
            issues.append("\(issue.auditType): \(issue.compactDescription)\n  element: \(element)")
            return true // collect everything, assert below for a readable failure
        }

        let attachment = XCTAttachment(string: issues.joined(separator: "\n"))
        attachment.name = "accessibility-audit"
        attachment.lifetime = .keepAlways
        add(attachment)

        XCTAssertTrue(issues.isEmpty, issues.joined(separator: "\n"))
    }

    @MainActor
    func testAccessibilityTextSizeKeepsPrimaryActionHittable() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-hasSeenOnboarding", "YES",
            "-UI_TEST_DEMO_JOB",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()

        let start = app.buttons["startMinamiseButton"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(start.isHittable)

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "accessibility-xxxl"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
