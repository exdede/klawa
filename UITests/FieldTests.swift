import XCTest

/// Which keyboard does iOS show in each kind of field? Run by scripts/sim-test.sh on a simulator
/// that has Klawa enabled.
final class FieldTests: XCTestCase {
    static let scenarios = ["plain", "ascii", "email", "url", "username", "loginForm", "loginFormEmail", "loginFormAscii",
                            "loginFormUntyped", "web", "webLogin", "password"]

    func testWhichKeyboardEachFieldGets() {
        var report: [String] = []
        for scenario in Self.scenarios {
            let app = XCUIApplication()
            app.launchArguments = ["-fieldTest", scenario]
            app.launch()
            let target = scenario == "password" ? app.secureTextFields["target"] : app.textFields["target"]
            XCTAssertTrue(target.waitForExistence(timeout: 20), scenario)
            target.tap()
            _ = app.buttons["Schowek"].waitForExistence(timeout: 5)
            // the last used keyboard may be Apple's: one tap on the globe goes to Klawa
            if scenario == "plain", !app.buttons["Schowek"].exists, app.buttons["Next keyboard"].exists {
                app.buttons["Next keyboard"].tap()
                _ = app.buttons["Schowek"].waitForExistence(timeout: 8)
            }
            if scenario == "plain" { print(app.debugDescription) }
            let klawa = app.buttons["Schowek"].exists
            report.append("KEYBOARD \(scenario): \(klawa ? "Klawa" : "Apple")")
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "field-\(scenario)"
            shot.lifetime = .keepAlways
            add(shot)
            app.terminate()
        }
        print(report.joined(separator: "\n"))
    }
}
