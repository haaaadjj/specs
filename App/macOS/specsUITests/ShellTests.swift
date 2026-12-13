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
        let emptyTitle = app.staticTexts["Your library is empty"]
        let emptyDescription = app.staticTexts.containing(
            NSPredicate(format: "value CONTAINS %@", "does not support adding materials yet")
        ).firstMatch
        XCTAssertTrue(emptyTitle.exists)
        XCTAssertTrue(emptyDescription.exists)
        let sidebarWasVisible = app.buttons["Hide Sidebar"].exists
        app.typeKey("s", modifierFlags: [.command, .control])
        XCTAssertTrue(app.buttons[sidebarWasVisible ? "Show Sidebar" : "Hide Sidebar"].waitForExistence(timeout: 3))
        app.typeKey("s", modifierFlags: [.command, .control])
        XCTAssertTrue(app.buttons[sidebarWasVisible ? "Hide Sidebar" : "Show Sidebar"].waitForExistence(timeout: 3))
        app.typeKey(",", modifierFlags: .command)
        let picker = app.popUpButtons["settings.appearance"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.label, "Appearance")
        let settings = app.windows.containing(.popUpButton, identifier: "settings.appearance").element
        let emptyTextFrame = emptyTitle.frame.union(emptyDescription.frame)
        if settings.frame.intersects(emptyTextFrame) {
            let titleBar = settings.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.05))
            let offset = emptyTextFrame.minY - settings.frame.maxY - 12
            titleBar.press(forDuration: 0.1, thenDragTo: titleBar.withOffset(CGVector(dx: 0, dy: offset)))
        }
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
            XCTAssertTrue(emptyTitle.exists)
            if appearance != "System" {
                let overlapsLibraryText = settings.frame.intersects(emptyTitle.frame.union(emptyDescription.frame))
                try auditAccessibility(in: app, appearance: appearance, overlapsLibraryText: overlapsLibraryText)
            }
        }
    }

    private func auditAccessibility(
        in app: XCUIApplication,
        appearance: String,
        overlapsLibraryText: Bool
    ) throws {
        // Record every audit failure and still check the other appearance.
        continueAfterFailure = true
        defer { continueAfterFailure = false }
        XCTAssertFalse(overlapsLibraryText, "Settings obscures Library text during the \(appearance) audit")
        try app.performAccessibilityAudit { issue in
            if let element = issue.element {
                print("Accessibility audit (\(appearance)): \(element.debugDescription)")
            }
            return false
        }
    }
}
