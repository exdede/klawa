import XCTest

/// Turns Klawa and Full Access on in the simulator's Settings, the way a person does it. Once per test run.
enum KlawaSetup {
    private static var done = false

    static func enable(_ test: XCTestCase) {
        guard !done else { return }
        done = true
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        var step = 0

        func shot() {
            step += 1
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            a.name = "setup-\(step)"
            a.lifetime = .keepAlways
            test.add(a)
        }
        /// The row (not the page title) whose label starts with this text; scrolls down to find it.
        func find(_ label: String, tries: Int = 8) -> XCUIElement? {
            let p = NSPredicate(format: "label BEGINSWITH %@", label)
            for i in 0..<tries {
                for q in [settings.cells.staticTexts, settings.cells.buttons, settings.buttons, settings.cells, settings.staticTexts] {
                    let e = q.matching(p).firstMatch
                    if e.exists, e.isHittable { return e }
                }
                if i < 3 { sleep(1) } else { settings.swipeUp(velocity: .slow) }
            }
            return nil
        }
        func tap(_ label: String) {
            guard let row = find(label) else {
                shot()
                print("SETUP no row \(label)")
                XCTFail("no row \(label)\n" + settings.debugDescription)
                return
            }
            row.tap()
            sleep(1)
            shot()
        }

        for label in ["General", "Keyboard", "Keyboards"] { tap(label) }
        if find("Klawa", tries: 2) == nil {
            tap("Add New Keyboard")
            tap("Klawa")
        }
        tap("Klawa")
        let access = settings.switches["Allow Full Access"].firstMatch
        XCTAssertTrue(access.waitForExistence(timeout: 10), settings.debugDescription)
        if access.value as? String != "1" { access.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        let allow = settings.alerts.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        sleep(1)
        shot()
        print("SETUP full access: \(access.value ?? "?")")

        guard ProcessInfo.processInfo.environment["AUTOFILL"] == "off" else { return }
        settings.terminate()
        settings.launch()
        for label in ["General", "AutoFill"] { tap(label) }
        let fill = settings.switches.matching(NSPredicate(format: "label CONTAINS 'Passwords'")).firstMatch
        XCTAssertTrue(fill.waitForExistence(timeout: 10), settings.debugDescription)
        if fill.value as? String == "1" { fill.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        sleep(2)
        shot()
        print("SETUP AutoFill: \(fill.value ?? "?")")
    }

    /// Light or dark for the whole simulator. scripts/sim-test.sh reads the file on the Mac and deletes it when done.
    static func appearance(dark: Bool) {
        let file = "/tmp/klawa-appearance"
        try? (dark ? "dark" : "light").write(toFile: file, atomically: true, encoding: .utf8)
        for _ in 0..<50 where FileManager.default.fileExists(atPath: file) { usleep(200_000) }
        sleep(1)
    }

    /// From Apple's keyboard to Klawa with the globe key. False when Klawa cannot be reached in this field.
    static func switchToKlawa(_ app: XCUIApplication) -> Bool {
        let klawa = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Schowek'")).firstMatch
        if klawa.waitForExistence(timeout: 3) { return true }
        for _ in 0..<4 {
            let globe = app.buttons.matching(NSPredicate(format: "label IN {'Next keyboard', 'Emoji'} OR identifier == 'globe'")).firstMatch
            guard globe.exists else { return false }
            globe.tap()
            if klawa.waitForExistence(timeout: 2) { return true }
        }
        return false
    }
}
