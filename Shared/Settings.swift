/// Keys in `WordStore.defaults`, written by the app and, for the layout and language, the keyboard.
enum SettingsKey {
    static let layout = "layout"
    static let haptics = "haptics"
    static let languageMode = "languageMode"
    static let autocorrect = "autocorrect"
    static let snippets = "snippets"
    static let keyPopup = "keyPopup"
    static let customWords = "customWords"
    /// true: the emoji key opens Klawa's own emoji panel; false (default): Apple's emoji keyboard.
    static let klawaEmoji = "klawaEmoji"
}

/// The owner's own words (names) with exact capitals: suggested, never autocorrected away.
enum CustomWords {
    static func load() -> [String] { WordStore.defaults.stringArray(forKey: SettingsKey.customWords) ?? [] }
    static func save(_ words: [String]) { WordStore.defaults.set(words, forKey: SettingsKey.customWords) }
}
