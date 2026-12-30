import Foundation
import KlawaCore

/// Learned words, corrections the owner took back, and own replacements. They live in the App Group, so the app can
/// show and delete them; nothing leaves the phone. Without Full Access there is no group and the keyboard falls back
/// to its own container (the app then has nothing to show).
enum WordStore {
    private static let keptKey = "keptWords"
    private static let userKey = "userWords"
    private static let userRevisionKey = "userWordsRevision"
    private static let replacementsKey = "replacements"
    private static let misspellingsKey = "misspellings"
    private static let migratedKey = "keptWordsMigrated"

    static let defaults = AppGroup.defaults ?? .standard

    private static func load<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    static var kept: KeptWords {
        get { load(keptKey) ?? KeptWords() }
        set { save(newValue, keptKey) }
    }

    static var userWords: UserWords {
        get { load(userKey) ?? UserWords() }
        set { save(newValue, userKey) }
    }

    /// Goes up when the app edits the learned words, so an open keyboard knows its copy is old.
    static var userRevision: Int {
        get { defaults.integer(forKey: userRevisionKey) }
        set { defaults.set(newValue, forKey: userRevisionKey) }
    }

    /// Lowercase typed text -> what replaces it.
    static var replacements: [String: String] {
        get { defaults.dictionary(forKey: replacementsKey) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: replacementsKey) }
    }

    /// Dictionary words the owner marked as misspellings, lowercase. Empty until they pick some.
    static var misspellings: Set<String> {
        get { Set(defaults.stringArray(forKey: misspellingsKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: misspellingsKey) }
    }

    /// False until the keyboard has turned its old "typed twice" words into kept words.
    static var migrated: Bool {
        get { defaults.bool(forKey: migratedKey) }
        set { defaults.set(newValue, forKey: migratedKey) }
    }

    /// Up to version 0.1 the learned words sat in the keyboard's own container, where the app cannot look.
    static func moveUserWordsToGroup() {
        let old = UserDefaults.standard
        guard AppGroup.defaults != nil, defaults.data(forKey: userKey) == nil, let data = old.data(forKey: userKey) else { return }
        defaults.set(data, forKey: userKey)
        if defaults.data(forKey: userKey) == data { old.removeObject(forKey: userKey) }
    }

    /// Autocorrect may change this word again.
    static func correctAgain(_ word: String) {
        var k = kept
        if k.forget(word) { kept = k }
    }

    /// Stop suggesting a learned word.
    static func forgetLearned(_ word: String) {
        var u = userWords
        u.forget(word)
        userWords = u
        userRevision += 1
    }
}
