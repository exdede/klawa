import XCTest

/// Turns Klawa and Full Access on in the simulator's Settings, the way a person does it. Once per test run.
enum KlawaSetup {
    private static var done = false

    static func enable(_ test: XCTestCase) {
        guard !done else { return }
        done = true
        let app = XCUIApplication()
        app.launchArguments = ["-fieldTest", "openSettings"]
        app.launch()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 30), "Settings did not open")
        func shot(_ name: String) {
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            a.name = name
            a.lifetime = .keepAlways
            test.add(a)
        }
        let row = settings.staticTexts["Keyboards"].firstMatch
        if !row.waitForExistence(timeout: 15) { settings.swipeUp() }
        shot("setup-1-app-page")
        XCTAssertTrue(row.waitForExistence(timeout: 5), settings.debugDescription)
        row.tap()
        for name in ["Klawa", "Allow Full Access"] {
            let toggle = settings.switches[name].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 10), settings.debugDescription)
            if toggle.value as? String != "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
            let allow = settings.alerts.buttons["Allow"].firstMatch
            if name != "Klawa", allow.waitForExistence(timeout: 5) { allow.tap() }
        }
        sleep(1)
        shot("setup-2-keyboards")
    }

    /// From Apple's keyboard to Klawa with the globe key. False when Klawa cannot be reached in this field.
    static func switchToKlawa(_ app: XCUIApplication) -> Bool {
        let klawa = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Schowek'")).firstMatch
        if klawa.waitForExistence(timeout: 3) { return true }
        for _ in 0..<3 {
            let globe = app.buttons.matching(NSPredicate(format: "label IN {'Next keyboard', 'Emoji'} OR identifier == 'globe'")).firstMatch
            guard globe.exists else { return false }
            globe.tap()
            if klawa.waitForExistence(timeout: 2) { return true }
        }
        return false
    }
}
