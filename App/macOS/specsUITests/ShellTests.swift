import XCTest

@MainActor
final class ShellTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLaunchAndKeyboardSettings() throws {
        let app = XCUIApplication()
        app.launchEnvironment["SPECS_UI_TEST_LIBRARY_ID"] = UUID().uuidString
        app.launch()
        defer { app.terminate() }

        let library = app.windows["library"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        let libraryTitle = library.title
        let emptyTitle = library.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Your library is empty", "Your library is empty")
        ).firstMatch
        let emptyDescription = library.staticTexts.containing(
            NSPredicate(format: "value CONTAINS %@", "Create a folder to organize and import materials.")
        ).firstMatch
        XCTAssertTrue(emptyTitle.exists)
        XCTAssertTrue(emptyDescription.exists)
        let sidebarWasVisible = app.buttons["Hide Sidebar"].exists
        app.typeKey("s", modifierFlags: [.command, .control])
        XCTAssertTrue(app.buttons[sidebarWasVisible ? "Show Sidebar" : "Hide Sidebar"].waitForExistence(timeout: 3))
        app.typeKey("s", modifierFlags: [.command, .control])
        XCTAssertTrue(app.buttons[sidebarWasVisible ? "Hide Sidebar" : "Show Sidebar"].waitForExistence(timeout: 3))
        app.typeKey(",", modifierFlags: .command)
        let pickerID = "settings.appearance"
        let settings = app.windows.containing(.popUpButton, identifier: pickerID).element
        let picker = settings.popUpButtons[pickerID]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.label, "Appearance")
        let original = try XCTUnwrap(picker.value as? String)
        defer {
            if app.state == .runningForeground {
                if !picker.exists {
                    app.typeKey(",", modifierFlags: .command)
                }
                if picker.waitForExistence(timeout: 5), picker.value as? String != original {
                    picker.click()
                    app.menuItems[original].click()
                }
            }
        }

        selectAppearance("Light", picker: picker, in: app)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(settings.waitForNonExistence(timeout: 5))
        XCTAssertTrue(library.wait(for: \.isHittable, toEqual: true, timeout: 5))
        print("Verified isolated Library launch, empty state, sidebar shortcut, and Light selection")
        try auditAccessibility(in: app, context: "Library, Light")

        // Keep the Library scene open while taking it offscreen for the Settings audits.
        app.typeKey("m", modifierFlags: .command)
        XCTAssertTrue(library.wait(for: \.isHittable, toEqual: false, timeout: 5))
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.label, "Appearance")
        XCTAssertEqual(picker.value as? String, "Light")
        XCTAssertFalse(library.isHittable)
        try auditAccessibility(in: app, context: "Settings, Light")

        selectAppearance("Dark", picker: picker, in: app)
        XCTAssertFalse(library.isHittable)
        try auditAccessibility(in: app, context: "Settings, Dark")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(settings.waitForNonExistence(timeout: 5))

        if !library.isHittable {
            app.menuBars.menuBarItems["Window"].click()
            app.menuItems[libraryTitle].click()
        }
        XCTAssertTrue(library.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(emptyTitle.exists)
        XCTAssertTrue(emptyDescription.exists)
        try auditAccessibility(in: app, context: "Library, Dark")

        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        selectAppearance("System", picker: picker, in: app)
        print("Verified Settings picker values Light, Dark, and System")
    }

    private func selectAppearance(_ appearance: String, picker: XCUIElement, in app: XCUIApplication) {
        picker.click()
        app.menuItems[appearance].click()
        let selected = NSPredicate(format: "value == %@", appearance)
        let change = XCTNSPredicateExpectation(predicate: selected, object: picker)
        wait(for: [change], timeout: 3)
        XCTAssertEqual(picker.label, "Appearance")
    }

    private func auditAccessibility(in app: XCUIApplication, context: String) throws {
        // Record all findings across both windows and appearances.
        continueAfterFailure = true
        defer { continueAfterFailure = false }
        try app.performAccessibilityAudit { issue in
            if let element = issue.element {
                print("Accessibility audit (\(context)): \(element.debugDescription)")
            }
            return false
        }
    }
}
