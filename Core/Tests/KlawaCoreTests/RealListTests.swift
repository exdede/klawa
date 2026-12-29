import XCTest
import KlawaCore

/// The word list that ships in the keyboard: everyday words must behave, and one keystroke must be quick.
final class RealListTests: XCTestCase {
    static let suggester: Suggester = {
        let keyboard = URL(fileURLWithPath: #filePath).deletingLastPathComponent() // KlawaCoreTests
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Keyboard")
        func read(_ name: String) -> String { try! String(contentsOf: keyboard.appendingPathComponent(name), encoding: .utf8) }
        var s = Suggester(lexicon: Lexicon(text: read("words.txt")), layout: .qwerty)
        s.next = NextWords(text: read("next.txt"))
        return s
    }()

    func fix(_ typed: String, _ language: LanguageMode) -> String? {
        Self.suggester.suggest(typed: typed, previous: nil, language: language, user: UserWords()).autocorrect
    }

    func testEverydayFixes() {
        for (typed, language, want) in [
            ("ill", LanguageMode.en, "I'll"), ("ill", .pl, "I'll"), ("im", .en, "I'm"), ("dont", .en, "don't"),
            ("youre", .en, "you're"),   ("i", .en, "I"),
            ("sie", .pl, "się"), ("zrobie", .pl, "zrobię"), ("zolw", .pl, "żółw"), ("nue", .pl, "nie"), ("wlasnie", .pl, "właśnie"),
            ("moze", .pl, "może"), ("dzieki", .pl, "dzięki"),
        ] { XCTAssertEqual(fix(typed, language), want, "\(typed) \(language)") }
    }

    func testRealWordsAreLeftAlone() {
        for w in ["ze", "laska", "nie", "to", "jest", "kot", "well", "were", "hell", "the", "ok", "no", "co"] {
            for language in LanguageMode.allCases { XCTAssertNil(fix(w, language), "\(w) \(language)") }
        }
    }

    func testMisspellingsAreCorrectedOnlyWhenTheOwnerMarksThem() {
        var s = Self.suggester
        for (typed, language, want) in [("teh", LanguageMode.en, "the"), ("becuase", .en, "because"), ("thier", .en, "their"),
                                        ("mnei", .pl, "mnie"), ("bradzo", .pl, "bardzo")] {
            XCTAssertNil(fix(typed, language), typed)
            s.misspellings = [typed]
            XCTAssertEqual(s.suggest(typed: typed, previous: nil, language: language, user: UserWords()).autocorrect, want)
        }
        s.misspellings = ["teh"]
        XCTAssertFalse(s.suggest(typed: "te", previous: nil, language: .en, user: UserWords()).words.contains("teh"))
    }

    func testWordsWithTwoLives() {
        XCTAssertNil(fix("im", .pl)) // "im dalej, tym lepiej"
        for w in ["donut", "tnę", "atm", "gonna", "woulda", "threes"] {
            for language in LanguageMode.allCases { XCTAssertNil(fix(w, language), "\(w) \(language)") }
        }
    }

    func testCompletions() {
        func words(_ typed: String, after previous: String? = nil, _ language: LanguageMode = .pl) -> [String] {
            Self.suggester.suggest(typed: typed, previous: previous, language: language, user: UserWords()).words
        }
        XCTAssertTrue(words("dzięku").contains("dziękuję"))
        XCTAssertTrue(words("św").allSatisfy { $0.hasPrefix("św") }, "\(words("św"))")
        XCTAssertTrue(words("beca", .en).contains("because"))
        for p in ["p", "z", "s", "n", "w"] { XCTAssertEqual(words(p).count, 3, p) }
    }

    func testSpeed() {
        var user = UserWords()
        for i in 0..<2500 { user.learn("słowo\(i)", after: nil, times: 2) }
        let clock = ContinuousClock()
        var worst = Duration.zero
        for typed in ["p", "z", "n", "pr", "po", "prz", "przep", "powiedzial", "nieprawdopodobn"] {
            var times: [Duration] = []
            for _ in 0..<7 { times.append(clock.measure { _ = Self.suggester.suggest(typed: typed, previous: "nie", language: .pl, user: user) }) }
            let median = times.sorted()[3]
            print("SPEED \(typed): \(median)")
            worst = max(worst, median)
        }
        #if !DEBUG
        XCTAssertLessThan(worst, .milliseconds(8), "one keystroke")
        #endif
    }
}
