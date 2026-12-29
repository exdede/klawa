import XCTest

/// Types on Klawa itself in the simulator and takes the screenshots shown to the owner.
final class KeyboardTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { continueAfterFailure = false }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.appearance = .light
    }

    private func open(_ args: [String], field: Bool = true) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        guard field else { return }
        let target = app.textFields["target"]
        XCTAssertTrue(target.waitForExistence(timeout: 20))
        target.tap()
        if !element("Schowek").waitForExistence(timeout: 6), app.buttons["Next keyboard"].exists { app.buttons["Next keyboard"].tap() }
        XCTAssertTrue(element("Schowek").waitForExistence(timeout: 8), "Klawa is not on screen\n" + app.debugDescription)
        sleep(2) // the word list loads
    }

    private func element(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func type(_ text: String) {
        for c in text { element(c == " " ? "Spacja" : String(c)).tap() }
    }

    private var value: String { app.textFields["target"].value as? String ?? "" }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testTwoUndosKeepAWord() {
        open(["-fieldTest", "plain", "-reset", "-en"])
        type("ill ")
        XCTAssertEqual(value, "I'll ")
        element("Usuń").tap()
        XCTAssertEqual(value, "ill")
        XCTAssertFalse(element("Cofnij").exists, "one undo is not a decision")
        type(" ")
        XCTAssertEqual(value, "ill ")
        type("ill ")
        XCTAssertEqual(value, "ill I'll ")
        element("Usuń").tap()
        XCTAssertTrue(element("Cofnij").waitForExistence(timeout: 3))
        shot("notice")
        type(" ill ")
        XCTAssertEqual(value, "ill ill ill ")
    }

    func testNoticeCanBeTakenBack() {
        open(["-fieldTest", "plain", "-reset", "-en"])
        type("ill ")
        element("Usuń").tap()
        type(" ill ")
        element("Usuń").tap()
        XCTAssertTrue(element("Cofnij").waitForExistence(timeout: 3))
        element("Cofnij").tap()
        type(" ill ")
        XCTAssertEqual(value, "ill ill I'll ")
    }

    func testLayoutSwitch() {
        open(["-fieldTest", "plain", "-reset", "-layout", "qwerty"])
        let e = element("e").frame
        element("Układ klawiszy").tap()
        shot("layout-colemak")
        XCTAssertNotEqual(element("e").frame.minY, e.minY) // e is on the home row in Colemak
        type("kot ")
        XCTAssertEqual(value, "kot ")
        open(["-fieldTest", "plain"])
        XCTAssertNotEqual(element("e").frame.minY, e.minY, "the choice is remembered")
        element("Układ klawiszy").tap()
        XCTAssertEqual(element("e").frame.minY, e.minY, accuracy: 1)
    }

    func testLoginFieldIsNotCorrected() {
        open(["-fieldTest", "ascii", "-reset", "-layout", "qwerty"])
        type("zolw ")
        XCTAssertEqual(value, "zolw ")
    }

    func testLooks() {
        for look in ["toggle", "keycap", "symbol"] {
            for dark in [false, true] {
                XCUIDevice.shared.appearance = dark ? .dark : .light
                open(["-fieldTest", "plain", "-reset", "-layout", "qwerty", "-look", look])
                type("dzi")
                shot("look-\(look)-\(dark ? "dark" : "light")")
            }
        }
        XCUIDevice.shared.appearance = .light
        open(["-fieldTest", "dark", "-reset", "-look", "toggle"])
        shot("app-asks-for-dark")
        open(["-fieldTest", "plain", "-reset"])
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        shot("landscape")
    }

    func testAppScreens() {
        for dark in [false, true] {
            let mode = dark ? "dark" : "light"
            XCUIDevice.shared.appearance = dark ? .dark : .light
            open(["-seed"], field: false)
            XCTAssertTrue(app.staticTexts["Klawa"].waitForExistence(timeout: 20))
            shot("app-main-\(mode)")
            app.swipeUp()
            element("Niepoprawiane słowa").tap()
            XCTAssertTrue(app.buttons["Poprawiaj znowu ill"].waitForExistence(timeout: 10))
            shot("app-kept-\(mode)")
            app.buttons["Poprawiaj znowu ill"].tap()
            XCTAssertTrue(app.buttons["Cofnij"].waitForExistence(timeout: 3))
            shot("app-kept-removed-\(mode)")
            app.navigationBars.buttons.firstMatch.tap()
            for (row, name) in [("Zamiany", "replacements"), ("Nauczone słowa", "learned"), ("Literówki w słowniku", "typos")] {
                element(row).tap()
                sleep(2)
                shot("app-\(name)-\(mode)")
                app.navigationBars.buttons.firstMatch.tap()
            }
        }
    }
}
