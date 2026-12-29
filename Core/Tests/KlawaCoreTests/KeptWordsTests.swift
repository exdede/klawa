import XCTest
import KlawaCore

final class KeptWordsTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testTwoUndosInARowBlock() {
        var k = KeptWords()
        XCTAssertFalse(k.undo("Ill", corrected: "I'll", at: t0))
        XCTAssertFalse(k.blocks("ill"))
        XCTAssertEqual(k.blocked, [])
        XCTAssertTrue(k.undo("ill", corrected: "I'll", at: t0 + 5)) // true only when it just got blocked
        XCTAssertTrue(k.blocks("ILL"))
        XCTAssertEqual(k.blocked, [KeptWords.Entry(typed: "ill", corrected: "I'll", undone: 2, date: t0 + 5)])
        XCTAssertFalse(k.undo("ill", corrected: "I'll", at: t0 + 9))
    }

    func testAcceptedCorrectionStartsTheCountAgain() {
        var k = KeptWords()
        k.undo("ill", corrected: "I'll", at: t0)
        XCTAssertTrue(k.accept("ill"))
        XCTAssertFalse(k.accept("ill")) // nothing changed: no need to save
        k.undo("ill", corrected: "I'll", at: t0)
        XCTAssertFalse(k.blocks("ill"))
        k.undo("ill", corrected: "I'll", at: t0)
        XCTAssertFalse(k.accept("ill")) // blocked words stay until removed
        XCTAssertTrue(k.blocks("ill"))
    }

    func testForgetAndAddByHand() {
        var k = KeptWords()
        k.add("exdede", at: t0)
        XCTAssertTrue(k.blocks("Exdede"))
        XCTAssertTrue(k.forget("EXDEDE"))
        XCTAssertFalse(k.blocks("exdede"))
        XCTAssertFalse(k.forget("exdede"))
        k.add("  ", at: t0)
        XCTAssertEqual(k.blocked, [])
    }

    func testNewestFirstAndCoding() throws {
        var k = KeptWords()
        k.add("b", at: t0)
        k.add("a", at: t0)
        k.add("c", at: t0 + 1)
        XCTAssertEqual(k.blocked.map(\.typed), ["c", "a", "b"])
        XCTAssertEqual(try JSONDecoder().decode(KeptWords.self, from: JSONEncoder().encode(k)), k)
    }

    func testOldHalfCountsAreDropped() {
        var k = KeptWords()
        for i in 0..<250 { k.undo("w\(i)", corrected: "x", at: t0 + Double(i)) }
        k.add("stays", at: t0)
        XCTAssertLessThanOrEqual(k.pendingCount, 200)
        XCTAssertTrue(k.blocks("stays"))
        k.undo("w249", corrected: "x", at: t0 + 999) // the newest one was kept
        XCTAssertTrue(k.blocks("w249"))
    }
}

final class UserWordsForgetTests: XCTestCase {
    func testForget() {
        var u = UserWords()
        u.learn("ill", after: "be", times: 2)
        u.learn("very", after: "ill")
        u.learn("fine", after: "be")
        u.forget("Ill")
        XCTAssertFalse(u.knows("ill"))
        XCTAssertNil(u.next["ill"])
        XCTAssertEqual(u.next["be"], ["fine": 1])
    }

    func testOnlyWordsSeenOnceAreEverDropped() {
        var u = UserWords()
        for i in 0..<3500 { u.learn("ważne\(i)", after: "bardzo\(i)", times: 2) }
        for i in 0..<7000 { u.learn("w\(i)", after: "p\(i)") }
        XCTAssertLessThanOrEqual(u.counts.count, 10_000)
        XCTAssertLessThanOrEqual(u.next.count, 10_000)
        XCTAssertTrue((0..<3500).allSatisfy { u.knows("ważne\($0)") && u.next["bardzo\($0)"] == ["ważne\($0)": 2] })
    }
}

/// Autocorrect with the owner's decisions: kept words, own replacements, names from Contacts.
final class DecisionTests: XCTestCase {
    let s = Suggester(lexicon: Lexicon(text: "I'll\te\t900\nhill\te\t300\nżółw\tp\t50\nanna\tp\t80\nona\tp\t9000\n"), layout: .qwerty)

    func fix(_ typed: String, _ language: LanguageMode = .pl, user: UserWords = UserWords(), kept: KeptWords = KeptWords(),
             rules: [String: String] = [:], names: [String] = []) -> String? {
        s.suggest(typed: typed, previous: nil, language: language, user: user, kept: kept, rules: rules, names: NameList(names)).autocorrect
    }

    func testKeptWordIsNotCorrectedButStillSuggested() {
        XCTAssertEqual(fix("ill"), "I'll")
        XCTAssertEqual(fix("ill", .en), "I'll")
        var kept = KeptWords()
        kept.undo("ill", corrected: "I'll", at: Date())
        XCTAssertEqual(fix("ill", kept: kept), "I'll") // one undo is not a decision yet
        kept.undo("ill", corrected: "I'll", at: Date())
        XCTAssertNil(fix("ill", kept: kept))
        XCTAssertEqual(s.suggest(typed: "ill", previous: nil, language: .en, user: UserWords(), kept: kept).words.first, "I'll")
        kept.forget("ill")
        XCTAssertEqual(fix("ill", kept: kept), "I'll")
    }

    func testTypingAWordOftenDoesNotSwitchItsCorrectionOff() {
        var user = UserWords()
        user.learn("ill", after: nil, times: 9) // e.g. typed in a field without autocorrect
        XCTAssertEqual(fix("ill", user: user), "I'll")
        user.learn("skibidi", after: nil, times: 3)
        user.learn("ona", after: nil, times: 3)
        XCTAssertEqual(s.correctedLearnedWords(user).map { "\($0.typed)>\($0.corrected)" }, ["ill>I'll"])
        XCTAssertEqual(s.learnedWords(user).map(\.word), ["ill", "skibidi"])
    }

    func testOwnReplacements() {
        XCTAssertEqual(fix("zw", rules: ["zw": "zaraz wracam"]), "zaraz wracam")
        XCTAssertEqual(fix("Zw", rules: ["zw": "zaraz wracam"]), "Zaraz wracam")
        XCTAssertEqual(fix("ona", rules: ["ona": "Ona"]), "Ona") // also for words that exist
        var kept = KeptWords()
        kept.add("zw", at: Date())
        XCTAssertEqual(fix("zw", kept: kept, rules: ["zw": "zaraz wracam"]), "zaraz wracam") // a rule was set on purpose
        XCTAssertEqual(fix("a", rules: ["a": "b"]), "b") // one letter is enough when the owner says so
    }

    func testContactNamesStay() {
        XCTAssertEqual(fix("onna"), "ona")
        XCTAssertNil(fix("onna", names: ["Onna"]))
        XCTAssertTrue(s.suggest(typed: "onn", previous: nil, language: .pl, user: UserWords(), names: NameList(["Onna"])).words.contains("Onna"))
    }

    func testKeptBeatsEnglishI() {
        let s = Suggester(lexicon: Lexicon(text: "I\te\t900\ni\tp\t800\n"), layout: .qwerty)
        var user = UserWords()
        user.learn("i", after: nil, times: 5) // typed all the time in Polish: English still makes it "I"
        XCTAssertEqual(s.suggest(typed: "i", previous: nil, language: .en, user: user).autocorrect, "I")
        var kept = KeptWords()
        kept.add("i", at: Date())
        XCTAssertNil(s.suggest(typed: "i", previous: nil, language: .en, user: user, kept: kept).autocorrect)
    }

    func testCapsSuggestions() {
        XCTAssertEqual(s.suggest(typed: "ZOLW", previous: nil, language: .pl, user: UserWords()).words.first, "ŻÓŁW")
        XCTAssertEqual(s.suggest(typed: "Z", previous: nil, language: .pl, user: UserWords()).words.first, "Żółw")
    }
}
