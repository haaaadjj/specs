import XCTest

@MainActor
final class ShellTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLaunchAndKeyboardSettings() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.windows["library"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Your library is empty"].exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "value CONTAINS %@", "does not support adding materials yet")).firstMatch.exists)
        let sidebarWasVisible = app.buttons["Hide Sidebar"].exists
        app.typeKey("s", modifierFlags: [.command, .control])
        XCTAssertTrue(app.buttons[sidebarWasVisible ? "Show Sidebar" : "Hide Sidebar"].waitForExistence(timeout: 3))
        app.typeKey("s", modifierFlags: [.command, .control])
        XCTAssertTrue(app.buttons[sidebarWasVisible ? "Hide Sidebar" : "Show Sidebar"].waitForExistence(timeout: 3))
        app.typeKey(",", modifierFlags: .command)
        let picker = app.popUpButtons["settings.appearance"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.label, "Appearance")
        let original = try XCTUnwrap(picker.value as? String)
        defer {
            if picker.exists, picker.value as? String != original {
                picker.click()
                app.menuItems[original].click()
            }
            app.terminate()
        }

        for appearance in ["Light", "Dark", "System"] {
            picker.click()
            app.menuItems[appearance].click()
            let selected = NSPredicate(format: "value == %@", appearance)
            let change = XCTNSPredicateExpectation(predicate: selected, object: picker)
            wait(for: [change], timeout: 3)
            XCTAssertEqual(picker.label, "Appearance")
            XCTAssertTrue(app.staticTexts["Your library is empty"].exists)
            if appearance != "System" {
                try app.performAccessibilityAudit()
            }
        }
    }
}
