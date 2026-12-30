import Foundation

/// What the owner typed, kept only on the phone: how often each word was used (new words are suggested after
/// two uses) and which word tends to follow which. What autocorrect must leave alone is in `KeptWords`.
public struct UserWords: Codable, Equatable {
    public private(set) var counts: [String: Int] = [:]
    public private(set) var next: [String: [String: Int]] = [:]
    /// `counts` keys sorted by folded spelling, to find learned words by prefix on every key.
    private var index: [Indexed] = []
    private struct Indexed: Equatable { let folded, word: String }

    private enum CodingKeys: CodingKey { case counts, next }

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        counts = try c.decode([String: Int].self, forKey: .counts)
        next = try c.decode([String: [String: Int]].self, forKey: .next)
        rebuildIndex()
    }

    private mutating func rebuildIndex() {
        index = counts.keys.map { Indexed(folded: Lexicon.fold($0), word: $0) }.sorted { ($0.folded, $0.word) < ($1.folded, $1.word) }
    }

    private func position(_ folded: String, _ word: String) -> Int {
        var lo = 0, hi = index.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if (index[mid].folded, index[mid].word) < (folded, word) { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// Typed words whose folded spelling starts with `prefix` (already folded).
    func words(startingWith prefix: String) -> [(folded: String, word: String)] {
        index[position(prefix, "")...].prefix { $0.folded.hasPrefix(prefix) }.map { ($0.folded, $0.word) }
    }

    public mutating func learn(_ word: String, after previous: String?, times: Int = 1) {
        let w = word.lowercased()
        guard !w.isEmpty else { return }
        if counts[w] == nil {
            let folded = Lexicon.fold(w)
            index.insert(Indexed(folded: folded, word: w), at: position(folded, w))
        }
        counts[w, default: 0] += times
        if let p = previous?.lowercased(), !p.isEmpty { next[p, default: [:]][w, default: 0] += times }
        // Only leftovers go: words and pairs seen once. What was used twice or more is the owner's to delete.
        if counts.count > Self.limit {
            counts = counts.filter { $0.value > 1 || $0.key == w }
            rebuildIndex()
        }
        if next.count > Self.limit { next = next.filter { $0.value.values.reduce(0, +) > 1 } }
    }

    static let limit = 10_000

    public func knows(_ word: String) -> Bool { (counts[word.lowercased()] ?? 0) >= 2 }

    /// Removes the word everywhere, as if it was never typed.
    public mutating func forget(_ word: String) {
        let w = word.lowercased()
        if counts.removeValue(forKey: w) != nil { rebuildIndex() }
        next[w] = nil
        for (p, following) in next where following[w] != nil {
            next[p]![w] = nil
            if next[p]!.isEmpty { next[p] = nil }
        }
    }
}

/// Likely next words from subtitles (scripts/gen-next.py); `<s>` = start of a sentence.
public struct NextWords {
    private var table: [LanguageMode: [String: [String]]] = [.pl: [:], .en: [:]]

    /// Parses `p|e<TAB>previous<TAB>next next ...` lines.
    public init(text: String) {
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            guard parts.count == 3 else { continue }
            table[parts[0] == "e" ? .en : .pl]![String(parts[1])] = parts[2].split(separator: " ").map(String.init)
        }
    }

    /// After `previous` (nil = sentence start), the typing language first.
    public func after(_ previous: String?, language: LanguageMode) -> [String] {
        let key = previous?.lowercased() ?? "<s>"
        return (table[language]?[key] ?? []) + (table[language.next]?[key] ?? [])
    }
}

/// Names from Contacts, ready for quick look-ups on every key.
public struct NameList {
    private let items: [(folded: String, name: String)]
    private let lower: Set<String>

    public init(_ names: [String]) {
        items = Set(names).sorted().map { (Lexicon.fold($0), $0) }
        lower = Set(names.map { $0.lowercased() })
    }

    func contains(_ lowercased: String) -> Bool { lower.contains(lowercased) }
    func starting(with key: String) -> [String] { items.filter { $0.folded.hasPrefix(key) }.map(\.name) }
}

public struct Suggestions: Equatable {
    /// Best first, never the typed word itself.
    public var words: [String] = []
    /// Replaces the typed word on space or punctuation.
    public var autocorrect: String?

    public init(words: [String] = [], autocorrect: String? = nil) {
        self.words = words
        self.autocorrect = autocorrect
    }
}

public struct Suggester {
    public let lexicon: Lexicon
    public var neighbors: [Character: Set<Character>]
    public var next: NextWords?
    /// Dictionary words the owner marked as misspellings in the app (lowercase): corrected and not suggested.
    public var misspellings: Set<String> = []

    /// True when the word counts as spelled right.
    public func isKnown(_ word: String) -> Bool { !misspellings.contains(word.lowercased()) && lexicon.contains(word) }

    public init(lexicon: Lexicon, layout: LayoutName) {
        self.lexicon = lexicon
        neighbors = letterNeighbors(layout)
    }

    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyz")

    /// `custom`: the owner's own words with exact capitals (names); always known, suggested first.
    /// `kept`: words the owner took back from autocorrect. `rules`: own replacements, lowercase typed -> text.
    /// `names`: from Contacts; never corrected, suggested after ordinary words.
    public func suggest(typed: String, previous: String?, language: LanguageMode, user: UserWords,
                        custom: [String] = [], kept: KeptWords = KeptWords(), rules: [String: String] = [:],
                        names: NameList = NameList([])) -> Suggestions {
        let learnedNext = previous.flatMap { user.next[$0.lowercased()] } ?? [:]
        let corpusNext = next?.after(previous, language: language) ?? []
        guard !typed.isEmpty else {
            var words = learnedNext.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(3).map(\.key)
            for w in corpusNext where words.count < 3 && !words.contains(where: { $0.lowercased() == w.lowercased() }) {
                words.append(w)
            }
            return Suggestions(words: words)
        }
        let likelyHere = Set(corpusNext).union(learnedNext.keys)
        let lower = typed.lowercased()
        let key = Lexicon.fold(typed)
        let typedHasPolish = lower != key && lower.contains { "ąćęłńóśźż".contains($0) }
        var best: [String: (score: Float, correction: Bool)] = [:]
        func add(_ word: String, _ score: Float, correction: Bool) {
            if !misspellings.isEmpty, misspellings.contains(word.lowercased()) { return }
            if let old = best[word], old.score >= score { return }
            best[word] = (score, correction)
        }
        func base(_ e: Lexicon.Entry) -> Float {
            let used = Float(user.counts[e.word.lowercased()] ?? 0)
            return e.logp + (e.language == language ? 0 : -1.1) + 0.7 * log(1 + used)
                + (likelyHere.contains(e.word) || likelyHere.contains(e.word.lowercased()) ? 2 : 0) // fits after the previous word
        }

        // same keys typed (any Polish letters) or a longer word starting with them: the most frequent ones, those
        // the owner uses, and those that fit after the previous word
        func consider(_ e: Lexicon.Entry, folded: String) {
            var score = base(e)
            if typedHasPolish && !e.word.lowercased().hasPrefix(lower) { score -= 2 } // typed ó on purpose
            if folded.count == key.count {
                add(e.word, score, correction: true)
            } else {
                add(e.word, score - 1, correction: false)
            }
        }
        for e in lexicon.exact(key) { consider(e, folded: key) }
        for e in lexicon.top(typedHasPolish ? 400 : 80, in: lexicon.range(prefix: key), language: language, penalty: 1.1) {
            consider(e, folded: Lexicon.fold(e.word))
        }
        for w in likelyHere {
            let folded = Lexicon.fold(w)
            guard folded.hasPrefix(key) else { continue }
            for e in lexicon.exact(folded) where e.word.lowercased() == w.lowercased() { consider(e, folded: folded) }
        }
        for (folded, w) in user.words(startingWith: key) {
            var known = false
            for e in lexicon.exact(folded) where e.word.lowercased() == w {
                known = true
                consider(e, folded: folded)
            }
            // words the owner taught the keyboard
            if !known, let n = user.counts[w], n >= 2 { add(w, log(Float(n)) - 12 - (folded.count == key.count ? 0 : 1), correction: false) }
        }
        // the owner's own words rank like very common words
        var customByFold: [String: String] = [:]
        for c in custom {
            let f = Lexicon.fold(c)
            customByFold[f] = c
            if f.hasPrefix(key) { add(c, f.count == key.count ? -5 : -6, correction: f.count == key.count) }
        }
        // one typo away (missing, extra, swapped or wrong letter)
        // (of two letters nearly every short word is "one typo away": "św" offered "w", so there only swapped letters count)
        if key.count >= 2 {
            let guesses: [(String, Float)] = key.count == 2 ? [(String(key.reversed()), 3.5)] : edits(of: key)
            for (edit, cost) in guesses {
                for e in lexicon.exact(edit) { add(e.word, base(e) - cost, correction: key.count >= 3) }
                if let c = customByFold[edit] { add(c, -5 - cost, correction: key.count >= 3) }
            }
        }
        for name in names.starting(with: key) { add(name, -11, correction: false) }

        best[typed] = nil
        best[lower] = nil
        let ranked = best.sorted { $0.value.score > $1.value.score || ($0.value.score == $1.value.score && $0.key < $1.key) }
        var result = Suggestions(words: ranked.prefix(3).map { Self.matchCase($0.key, typed) })
        result.autocorrect = autocorrection(typed: typed, lower: lower, language: language, custom: custom, rules: rules,
                                            kept: kept.blocks(typed) || names.contains(lower),
                                            top: ranked.first { $0.value.correction && $0.value.score > -17 }?.key)
        if let a = result.autocorrect, let i = result.words.firstIndex(of: a), i > 0 {
            result.words.remove(at: i)
            result.words.insert(a, at: 0)
        } else if let a = result.autocorrect, !result.words.contains(a) {
            result.words = [a] + result.words.prefix(2)
        }
        return result
    }

    private func autocorrection(typed: String, lower: String, language: LanguageMode, custom: [String],
                                rules: [String: String], kept: Bool, top: String?) -> String? {
        if let text = rules[lower] { // set by the owner on purpose, so it beats everything else
            let fixed = Self.matchCase(text, typed)
            return fixed == typed ? nil : fixed
        }
        guard typed.dropFirst().allSatisfy({ !$0.isUppercase }) else { return nil } // CAPS = on purpose
        guard !kept else { return nil }
        if let own = custom.first(where: { $0.lowercased() == lower }) { return own == typed ? nil : own } // "ewa" -> "Ewa"
        if isKnown(typed) {
            // Only when typing English: "i" -> "I", and "im" -> "I'm" although "im" is a Polish word
            guard language == .en, lower == typed else { return nil }
            let same = lexicon.exact(Lexicon.fold(typed)).filter { $0.language == .en }
            if let spelled = same.first(where: { $0.word.lowercased() == lower }) { return spelled.word == lower ? nil : spelled.word }
            return same.first { $0.word.contains("'") }?.word
        }
        guard typed.count >= 2 else { return nil }
        return top.map { Self.matchCase($0, typed) }
    }

    /// Learned words that autocorrect would change, with the change. Before `KeptWords` existed, two uses were enough
    /// to switch correcting off for a word; the keyboard turns those into kept words once, so the owner sees them.
    public func correctedLearnedWords(_ user: UserWords, custom: [String] = []) -> [(typed: String, corrected: String)] {
        user.counts.filter { $0.value >= 2 && !lexicon.contains($0.key) }.keys.sorted().compactMap { w in
            for language in LanguageMode.allCases {
                if let fix = suggest(typed: w, previous: nil, language: language, user: UserWords(), custom: custom).autocorrect { return (w, fix) }
            }
            return nil
        }
    }

    /// Words the owner uses that are in no dictionary, most used first.
    public func learnedWords(_ user: UserWords) -> [(word: String, uses: Int)] {
        user.counts.filter { $0.value >= 2 && !lexicon.contains($0.key) }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { ($0.key, $0.value) }
    }

    /// Every spelling one edit away, with its cost (a neighbor key is a cheaper mistake).
    func edits(of key: String) -> [(String, Float)] {
        let chars = Array(key)
        var out: [(String, Float)] = []
        func s(_ a: [Character]) -> String { String(a) }
        for i in chars.indices {
            var d = chars; d.remove(at: i); out.append((s(d), 4.5))
            if i + 1 < chars.count {
                var t = chars; t.swapAt(i, i + 1); out.append((s(t), 3.5))
            }
            for c in Self.alphabet where c != chars[i] {
                var r = chars; r[i] = c
                out.append((s(r), neighbors[chars[i]]?.contains(c) == true ? 2.5 : 5))
            }
        }
        for i in 0...chars.count {
            for c in Self.alphabet {
                var n = chars; n.insert(c, at: i); out.append((s(n), 4.5))
            }
        }
        return out
    }

    /// "Zolw" -> "Żółw", "ZOLW" -> "ŻÓŁW"; "I" stays "I".
    static func matchCase(_ word: String, _ typed: String) -> String {
        if typed.count > 1, typed.contains(where: \.isUppercase), !typed.contains(where: \.isLowercase) { return word.uppercased() }
        guard let first = typed.first, first.isUppercase else { return word }
        return word.prefix(1).uppercased() + word.dropFirst()
    }
}
