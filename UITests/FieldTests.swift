import XCTest

/// Which keyboard does iOS show in each kind of field? Run by scripts/sim-test.sh on a simulator
/// that has Klawa enabled.
final class FieldTests: XCTestCase {
    static let scenarios = ["plain", "ascii", "email", "url", "username", "loginForm", "loginFormEmail", "loginFormAscii",
                            "loginFormUntyped", "web", "webLogin", "password"]

    func testWhichKeyboardEachFieldGets() {
        KlawaSetup.enable(self)
        var report: [String] = []
        for scenario in Self.scenarios {
            let app = XCUIApplication()
            app.launchArguments = ["-fieldTest", scenario]
            app.launch()
            let target = scenario == "password" ? app.secureTextFields["target"] : app.textFields["target"]
            XCTAssertTrue(target.waitForExistence(timeout: 20), scenario)
            target.tap()
            // start from Klawa in an ordinary field; after that iOS alone decides
            if scenario == "plain" { XCTAssertTrue(KlawaSetup.switchToKlawa(app), app.debugDescription) }
            let klawa = app.buttons["Schowek"].waitForExistence(timeout: 3)
            let passwords = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Passwords'")).firstMatch.exists
            report.append("KEYBOARD \(scenario): \(klawa ? "Klawa" : "Apple")\(passwords ? " (password AutoFill)" : "")")
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "field-\(scenario)"
            shot.lifetime = .keepAlways
            add(shot)
            app.terminate()
        }
        print(report.joined(separator: "\n"))
    }
}
