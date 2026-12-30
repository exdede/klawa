import UIKit
import KlawaCore

/// Input view that lets `playInputClick()` play the system keyboard click.
final class KlawaInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}

final class KeyboardViewController: UIInputViewController {
    private var state = KeyboardState()
    private let keyboard = KeyboardView()
    private let bar = SuggestionBar()
    private var emojiPanel: EmojiPanel?
    private var clipboardPanel: ClipboardPanel?
    private var snippetsPanel: SnippetsPanel?
    /// Copied texts; stays in the keyboard's own container, unpinned ones expire after an hour.
    private var clipboard = ClipboardHistory()
    /// Just copied and not pasted yet: offered in the suggestion bar.
    private var freshClip: String?
    private static let clipboardKey = "clipboard"
    private static let clipboardChangeKey = "clipboardChangeCount"
    private var layoutName = LayoutName.qwerty
    private var haptics = true
    private var autocorrect = true
    private var klawaEmoji = false
    private var customWords: [String] = []
    private var languageMode = LanguageMode.pl
    private var lastSpaceAt: TimeInterval?
    private var lastKeyboardType: UIKeyboardType?
    private let feedback = UIImpactFeedbackGenerator(style: .light)
    private static let recentsKey = "emojiRecents"

    /// Loaded once per keyboard process, off the main thread.
    private static var lexicon: Lexicon?
    private static var nextWords: NextWords?
    private static var lexiconLoading = false
    private static var migrating = false
    private static let emojiSearch = EmojiSearch(text: Bundle.main.url(forResource: "emoji-keywords", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")
    private var suggester: Suggester?
    /// Learned words; never leave the phone.
    private var userWords = UserWords()
    private var unsavedWords: [(word: String, previous: String?, times: Int)] = []
    private var userRevision = 0
    /// Words the owner took back from autocorrect, their own replacements, and names from Contacts.
    private var kept = KeptWords()
    private var ownReplacements: [String: String] = [:]
    private var systemReplacements: [String: String] = [:]
    private var names = NameList([])
    private enum SlotAction { case word(String), keepTyped(String), math(String), paste(String), emoji(String) }
    private var slotActions: [SlotAction?] = []
    /// The autocorrection just made; backspace right after it puts `original` back. `after`: what was typed after the word.
    private var lastCorrection: (original: String, corrected: String, after: String, byRule: Bool)?
    /// The word just put back with backspace: not corrected again when it is finished.
    private var putBack: String?
    /// The space before the cursor came with a tapped suggestion.
    private var spaceAddedByKeyboard = false
    /// Shown in the bar instead of suggestions until the next key.
    private var notice: (text: String, action: (() -> Void)?)?
    private var spaceFlash: String?
    private var flashCount = 0
    /// Emoji search or translator: keys then type into the bar, not the document.
    private enum BarMode { case emojiSearch, translate }
    private var barMode: BarMode?
    private var barText = ""
    private var translation = ""
    private var translationFailed = false
    private let translator = Translator()
    private var suggestionsScheduled = false
    private var heights: (all: NSLayoutConstraint, bar: NSLayoutConstraint)?

    override func loadView() {
        let input = KlawaInputView(frame: .zero, inputViewStyle: .keyboard)
        input.allowsSelfSizing = true
        view = input
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        for v in [bar, keyboard] as [UIView] { // keyboard last: it takes touches a bit above its top
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        let height = view.heightAnchor.constraint(equalToConstant: KeyStyle.keyboardHeight)
        height.priority = UILayoutPriority(999)
        let barHeight = bar.heightAnchor.constraint(equalToConstant: KeyStyle.topBarHeight)
        heights = (height, barHeight)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            barHeight,
            keyboard.topAnchor.constraint(equalTo: bar.bottomAnchor),
            keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            height,
        ])

        keyboard.popupHost = view
        keyboard.onPress = { [weak self] in self?.press() }
        keyboard.onInsert = { [weak self] in self?.insert($0) }
        keyboard.onKey = { [weak self] in self?.handle($0) }
        keyboard.onBackspace = { [weak self] in self?.backspace($0) }
        keyboard.onCursorMove = { [weak self] in self?.moveCursor($0) }
        keyboard.onGlobe = { [weak self] view, event in self?.handleInputModeList(from: view, with: event) }
        keyboard.letterOdds = { [weak self] letters in self?.letterOdds(letters) }
        bar.onSlot = { [weak self] in self?.pickSlot($0) }
        bar.onEmoji = { [weak self] in self?.insertEmoji($0) }
        bar.onCloseSearch = { [weak self] in self?.closeSearch() }
        bar.onClipboard = { [weak self] in self?.showClipboard() }
        bar.onSnippets = { [weak self] in self?.showSnippets() }
        bar.onTranslate = { [weak self] in self?.openTranslate() }
        bar.onTranslationTap = { [weak self] in
            guard let self, !self.translation.isEmpty else { return } // nothing to insert yet: keep the translator open
            self.insertTranslation()
            self.closeSearch()
        }
        bar.onLayout = { [weak self] in self?.switchLayout() }
        bar.onNoticeAction = { [weak self] in self?.runNoticeAction() }
        if let data = UserDefaults.standard.data(forKey: Self.clipboardKey),
           let saved = try? JSONDecoder().decode(ClipboardHistory.self, from: data) {
            clipboard = saved
        }
        WordStore.moveUserWordsToGroup()
        requestSupplementaryLexicon { [weak self] lexicon in
            var names: [String] = [], replacements: [String: String] = [:]
            for e in lexicon.entries {
                if e.userInput.lowercased() == e.documentText.lowercased() { names.append(e.documentText) } else { replacements[e.userInput.lowercased()] = e.documentText }
            }
            DispatchQueue.main.async {
                self?.names = NameList(names)
                self?.systemReplacements = replacements
            }
        }
        registerForTraitChanges([UITraitVerticalSizeClass.self]) { (controller: KeyboardViewController, _: UITraitCollection) in
            controller.applySize()
        }
    }

    /// Lower keys when the phone is sideways, so the text field stays visible.
    private func applySize() {
        KeyStyle.compact = traitCollection.verticalSizeClass == .compact
        heights?.all.constant = KeyStyle.keyboardHeight
        heights?.bar.constant = KeyStyle.topBarHeight
        keyboard.setNeedsLayout()
    }

    /// Some apps ask for a dark keyboard while the phone is in light mode.
    private func applyAppearance() {
        let style: UIUserInterfaceStyle = textDocumentProxy.keyboardAppearance == .dark ? .dark : .unspecified
        if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // iOS holds touches near the screen edges back for its edge gestures, so q, a, o, p,
        // shift and backspace came late or after the next key. The keyboard wants them at once.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveUserWords(now: true)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadSettings()
        loadWords()
        loadLexicon()
        applySize()
        applyAppearance()
        hideEmoji()
        barMode = nil
        lastCorrection = nil
        putBack = nil
        notice = nil
        spaceFlash = nil
        let saved = clipboard
        clipboard.expire(now: Date())
        if clipboard != saved { saveClipboard() } // gone from the phone's storage too, not only from the list
        captureClipboard()
        state = KeyboardState()
        lastKeyboardType = textDocumentProxy.keyboardType
        state.page = startPage()
        lastSpaceAt = nil
        feedback.prepare()
        warnBeforeExpiry()
        refresh()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        captureClipboard()
        applyAppearance()
        if textDocumentProxy.keyboardType != lastKeyboardType {
            lastKeyboardType = textDocumentProxy.keyboardType
            state.page = startPage()
        }
        refresh()
    }

    // MARK: settings and layout

    private func loadSettings() {
        let d = WordStore.defaults // the App Group, or the keyboard's own container without Full Access
        layoutName = d.string(forKey: SettingsKey.layout).flatMap(LayoutName.init(rawValue:)) ?? .qwerty
        bar.layoutName = layoutName
        haptics = d.object(forKey: SettingsKey.haptics) as? Bool ?? true
        autocorrect = d.object(forKey: SettingsKey.autocorrect) as? Bool ?? true
        keyboard.showsBubble = d.bool(forKey: SettingsKey.keyPopup)
        klawaEmoji = d.bool(forKey: SettingsKey.klawaEmoji)
        customWords = CustomWords.load()
        languageMode = d.string(forKey: SettingsKey.languageMode).flatMap(LanguageMode.init(rawValue:)) ?? .pl
        applyLanguage()
    }

    private func loadWords() {
        userWords = WordStore.userWords
        userRevision = WordStore.userRevision
        kept = WordStore.kept
        ownReplacements = WordStore.replacements
    }

    private func switchLayout() {
        press()
        layoutName = layoutName.next
        WordStore.defaults.set(layoutName.rawValue, forKey: SettingsKey.layout)
        bar.layoutName = layoutName
        loadLexicon() // which letters are neighbors changed, so typos cost differently
        state.page = .letters
        flashSpace(layoutName.title)
        UIAccessibility.post(notification: .announcement, argument: layoutName.title)
    }

    /// The space bar names what was just switched for a moment, like iOS does with languages.
    private func flashSpace(_ text: String) {
        spaceFlash = text
        flashCount += 1
        let mine = flashCount
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            guard let self, self.flashCount == mine else { return }
            self.spaceFlash = nil
            self.refresh()
        }
    }

    private func applyLanguage() {
        // Sets the Apple dictation language (verified on the phone); suggestions also favor it.
        primaryLanguage = languageMode == .en ? "en-US" : "pl-PL"
    }

    private func loadLexicon() {
        if let lexicon = Self.lexicon {
            if suggester == nil || suggester?.neighbors != letterNeighbors(layoutName) {
                suggester = Suggester(lexicon: lexicon, layout: layoutName)
            }
            suggester?.next = Self.nextWords
            suggester?.misspellings = WordStore.misspellings
            migrateLearnedWords()
            return
        }
        guard !Self.lexiconLoading else { return }
        Self.lexiconLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let lexicon = Bundle.main.url(forResource: "words", withExtension: "txt")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                .map(Lexicon.init(text:))
            _ = KeyboardViewController.emojiSearch // parse it here too, not on the first keystroke
            let next = Bundle.main.url(forResource: "next", withExtension: "txt")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                .map(NextWords.init(text:))
            DispatchQueue.main.async { [weak self] in
                KeyboardViewController.lexicon = lexicon
                KeyboardViewController.nextWords = next
                KeyboardViewController.lexiconLoading = false
                guard let self, lexicon != nil else { return }
                self.loadLexicon()
                self.scheduleSuggestions()
            }
        }
    }

    /// Before kept words existed, two uses switched autocorrect off for a word, slips included. Moves those words to
    /// the list the app shows, once.
    private func migrateLearnedWords() {
        guard !WordStore.migrated, !Self.migrating, let suggester else { return }
        Self.migrating = true
        let words = userWords, custom = customWords
        DispatchQueue.global(qos: .utility).async {
            let found = suggester.correctedLearnedWords(words, custom: custom)
            DispatchQueue.main.async { [weak self] in
                var stored = WordStore.kept
                for w in found where !stored.blocks(w.typed) { stored.add(w.typed, corrected: w.corrected, at: Date()) }
                WordStore.kept = stored
                WordStore.migrated = true
                self?.kept = stored
            }
        }
    }

    /// Normal text, where the host did not turn autocorrection off. Not logins, addresses, codes and the like: a
    /// nickname is not a word to correct, and nothing typed there is remembered.
    private var plainText: Bool {
        let proxy = textDocumentProxy
        let types: [UIKeyboardType] = [.emailAddress, .URL, .asciiCapable, .asciiCapableNumberPad, .numberPad, .decimalPad, .phonePad]
        guard !types.contains(proxy.keyboardType ?? .default), proxy.autocorrectionType != .no, proxy.isSecureTextEntry != true else { return false }
        let content: [UITextContentType] = [.username, .password, .newPassword, .oneTimeCode, .emailAddress, .URL, .creditCardNumber]
        guard let type = proxy.textContentType ?? nil else { return true }
        return !content.contains(type)
    }

    private static let saveQueue = DispatchQueue(label: "klawa.words")

    /// `now`: the keyboard is closing, so wait for it; otherwise typing must not.
    private func saveUserWords(now: Bool = false) {
        guard !unsavedWords.isEmpty else { return }
        if WordStore.userRevision != userRevision { // the app deleted words meanwhile: keep them deleted
            var stored = WordStore.userWords
            for w in unsavedWords { stored.learn(w.word, after: w.previous, times: w.times) }
            userWords = stored
            userRevision = WordStore.userRevision
        }
        unsavedWords = []
        let words = userWords
        if now {
            Self.saveQueue.sync { WordStore.userWords = words }
        } else {
            Self.saveQueue.async { WordStore.userWords = words }
        }
    }

    private func learn(_ word: String, after previous: String?, times: Int = 1) {
        guard plainText, !word.contains(" ") else { return }
        userWords.learn(word, after: previous, times: times)
        unsavedWords.append((word, previous, times))
        if unsavedWords.count >= 25 { saveUserWords() }
    }

    /// Changes the stored list, not only this copy: the app may have edited it since.
    private func changeKept(_ change: (inout KeptWords) -> Bool) {
        var stored = WordStore.kept
        if change(&stored) { WordStore.kept = stored }
        kept = stored
    }

    /// The autocorrection was left in the text, so an earlier undo of that word was a slip.
    private func settleCorrection() {
        if let c = lastCorrection, kept.accept(c.original) { changeKept { $0.accept(c.original) } }
        lastCorrection = nil
    }

    /// Counts one undo; the second in a row stops correcting the word, and the bar says so.
    private func countUndo(_ typed: String, corrected: String) {
        var blocked = false
        changeKept {
            blocked = $0.undo(typed, corrected: corrected, at: Date())
            return true
        }
        guard blocked else { return }
        notice = ("Nie poprawiam już „\(typed)”", { [weak self] in self?.changeKept { $0.forget(typed) } })
    }

    private func runNoticeAction() {
        press()
        notice?.action?()
        notice = nil
        scheduleSuggestions()
    }

    /// With a free Apple ID Klawa stops opening after 7 days; says so once a day when less than a day is left.
    private func warnBeforeExpiry() {
        guard let expires = AppGroup.expires, expires.timeIntervalSinceNow < 24 * 3600 else { return }
        let today = Calendar.current.startOfDay(for: Date())
        guard UserDefaults.standard.object(forKey: "expiryNotice") as? Date != today else { return }
        UserDefaults.standard.set(today, forKey: "expiryNotice")
        let day = Calendar.current.isDateInToday(expires) ? "dziś" : "jutro"
        notice = ("Klawa wygaśnie \(day) o \(expires.formatted(date: .omitted, time: .shortened))", nil)
    }

    private func startPage() -> Page {
        let numeric: [UIKeyboardType] = [.numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad, .numbersAndPunctuation]
        return numeric.contains(textDocumentProxy.keyboardType ?? .default) ? .numbers : .letters
    }

    private func currentRows() -> [[Key]] {
        var rows = keyRows(layoutName, page: state.page)
        var bottom = rows[3]
        var spaceDelta = 0.0
        if let dot = bottom.firstIndex(where: { $0.kind == .character(".") }) {
            switch textDocumentProxy.keyboardType ?? .default {
            case .emailAddress:
                bottom.insert(Key(.character("@")), at: dot)
                spaceDelta += 1
            case .URL:
                bottom.insert(Key(.character("/"), alternates: [".com", ".pl", ".org", ".net"]), at: dot)
                spaceDelta += 1
            default:
                break
            }
        }
        if needsInputModeSwitchKey {
            bottom.insert(Key(.globe, width: 1.1), at: 1)
            spaceDelta += 1.1
        }
        if spaceDelta > 0, let s = bottom.firstIndex(where: { $0.kind == .space }) {
            bottom[s] = Key(.space, width: bottom[s].width - spaceDelta)
        }
        rows[3] = bottom
        return rows
    }

    private func refresh() {
        let language = languageMode == .pl ? (key: "PL", space: "Polski") : (key: "EN", space: "English")
        keyboard.configure(rows: currentRows(), uppercase: state.page == .letters && state.shift != .off, shift: state.shift,
                           languageLabel: language.key, spaceLabel: spaceFlash ?? language.space, returnLabel: returnLabel())
        scheduleSuggestions()
    }

    // MARK: suggestions

    /// One update per run-loop pass, however many keys changed the text.
    private func scheduleSuggestions() {
        guard !suggestionsScheduled else { return }
        suggestionsScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.suggestionsScheduled = false
            self?.updateSuggestions()
        }
    }

    private func updateSuggestions() {
        switch barMode {
        case .emojiSearch?:
            return bar.showSearch(query: barText, emoji: Self.emojiSearch.search(barText))
        case .translate?:
            let result = translationFailed ? "Pobierz polski i angielski: apka Klawa → Tłumacz" : translation
            return bar.showTranslate(direction: languageMode == .pl ? "PL → EN" : "EN → PL", query: barText, result: result)
        case nil:
            break
        }
        if let notice { return bar.showNotice(notice.text, action: notice.action == nil ? nil : "Cofnij") }
        let before = textDocumentProxy.documentContextBeforeInput
        if let math = MathEval.result(contextBefore: before) {
            slotActions = [nil, .math(math.insert), nil]
            bar.show([nil, math.display, nil], highlighted: nil)
            return
        }
        guard let suggester else {
            slotActions = []
            bar.show([], highlighted: nil)
            return
        }
        let typed = TextOps.currentWord(contextBefore: before)
        if typed.isEmpty, let clip = freshClip {
            let extracted = ClipExtract.items(in: clip)
            slotActions = [extracted.first.map { SlotAction.paste($0) }, .paste(clip), extracted.dropFirst().first.map { SlotAction.paste($0) }]
            bar.show([extracted.first, "📋 " + clip.trimmingCharacters(in: .whitespacesAndNewlines), extracted.dropFirst().first], highlighted: nil)
            return
        }
        if !typed.isEmpty, textDocumentProxy.documentContextAfterInput?.first?.isLetter == true {
            slotActions = [] // cursor inside a word: a tapped suggestion would leave its other half behind
            return bar.show([], highlighted: nil)
        }
        let previous = TextOps.previousWord(contextBefore: before)
        let s = suggest(suggester, typed: typed, previous: previous)
        let fix = correction(s, typed: typed)
        let w = s.words
        if typed.isEmpty {
            slotActions = [w.count > 1 ? .word(w[1]) : nil, w.first.map { SlotAction.word($0) }, w.count > 2 ? .word(w[2]) : nil]
            // emoji for the word just finished goes after it: "pizza " -> 🍕
            if let e = previous.flatMap({ Self.emojiSearch.exact($0).first }) { slotActions[0] = .emoji(e) }
        } else {
            let middle = fix ?? w.first
            slotActions = [.keepTyped(typed), middle.map { SlotAction.word($0) }, w.first { $0 != middle }.map { SlotAction.word($0) }]
            // emoji for the word being typed replaces it, like iOS
            if let e = Self.emojiSearch.exact(typed).first { slotActions[2] = .emoji(e) }
        }
        bar.show(slotActions.map { action -> String? in
            switch action {
            case .word(let w)?: return w
            case .keepTyped(let t)?: return languageMode == .pl ? "„\(t)”" : "“\(t)”"
            case .emoji(let e)?: return e
            case .math?, .paste?, nil: return nil
            }
        }, highlighted: fix != nil ? 1 : nil)
    }

    private func suggest(_ suggester: Suggester, typed: String, previous: String?) -> Suggestions {
        suggester.suggest(typed: typed, previous: previous, language: languageMode, user: userWords, custom: customWords, kept: kept,
                          rules: systemReplacements.merging(ownReplacements) { $1 }, names: names)
    }

    /// What space will turn the typed word into, if anything.
    private func correction(_ s: Suggestions, typed: String) -> String? {
        guard autocorrect, plainText, typed != putBack,
              TextOps.isWholeWord(contextBefore: textDocumentProxy.documentContextBeforeInput,
                                  contextAfter: textDocumentProxy.documentContextAfterInput) else { return nil }
        return s.autocorrect
    }

    private func pickSlot(_ i: Int) {
        guard i < slotActions.count, let action = slotActions[i] else { return }
        press()
        let before = textDocumentProxy.documentContextBeforeInput
        let typed = TextOps.currentWord(contextBefore: before)
        let previous = TextOps.previousWord(contextBefore: before)
        settleCorrection()
        lastSpaceAt = nil
        spaceAddedByKeyboard = false
        switch action {
        case .math(let s):
            textDocumentProxy.insertText(s)
        case .paste(let s):
            textDocumentProxy.insertText(s)
            freshClip = nil
        case .emoji(let e):
            for _ in typed { textDocumentProxy.deleteBackward() }
            textDocumentProxy.insertText(e + " ")
            let recents = UserDefaults.standard.stringArray(forKey: Self.recentsKey) ?? []
            UserDefaults.standard.set(EmojiCatalog.addRecent(e, to: recents), forKey: Self.recentsKey)
        case .keepTyped(let t):
            // the same as an undo: once keeps it now, twice in a row for good
            if t != putBack, let fix = suggester.flatMap({ correction(suggest($0, typed: t, previous: previous), typed: t) }) {
                countUndo(t, corrected: fix)
            }
            textDocumentProxy.insertText(" ")
            learn(t, after: previous)
            spaceAddedByKeyboard = true
        case .word(let w):
            // undone once and then picked by hand: the undo was a slip. Words already on the list stay there; the
            // owner takes them off in the app.
            if !typed.isEmpty, !kept.blocks(typed), kept.entry(typed)?.corrected?.lowercased() == w.lowercased() { changeKept { $0.forget(typed) } }
            for _ in typed { textDocumentProxy.deleteBackward() }
            textDocumentProxy.insertText(w + " ")
            learn(w, after: previous)
            spaceAddedByKeyboard = true
        }
        putBack = nil
        state.typedCharacter()
        refresh()
    }

    /// Before space, return or punctuation (`mark`): autocorrect the word just typed, then learn it.
    private func finishWord(_ mark: String) {
        let before = textDocumentProxy.documentContextBeforeInput
        let typed = TextOps.currentWord(contextBefore: before)
        guard !typed.isEmpty, TextOps.isWholeWord(contextBefore: before, contextAfter: textDocumentProxy.documentContextAfterInput) else { return }
        let previous = TextOps.previousWord(contextBefore: before)
        var word = typed
        if let suggester, let fix = correction(suggest(suggester, typed: typed, previous: previous), typed: typed) {
            for _ in typed { textDocumentProxy.deleteBackward() }
            textDocumentProxy.insertText(fix)
            let key = typed.lowercased()
            lastCorrection = (typed, fix, mark, ownReplacements[key] != nil || systemReplacements[key] != nil)
            word = fix
        }
        putBack = nil
        learn(word, after: previous)
    }

    private func letterOdds(_ letters: [String]) -> [Double]? {
        guard barMode != .emojiSearch, barMode == .translate || plainText, let lexicon = Self.lexicon else { return nil }
        let context = barMode == .translate ? barText : textDocumentProxy.documentContextBeforeInput
        let prefix = Lexicon.fold(TextOps.currentWord(contextBefore: context))
        let weights: [LanguageMode: Double] = languageMode == .pl ? [.pl: 1, .en: 0.4] : [.en: 1, .pl: 0.4]
        return lexicon.nextLetterMass(prefix: prefix, letters: letters, weights: weights)
    }

    private func returnLabel() -> String? {
        switch textDocumentProxy.returnKeyType ?? .default {
        case .go: return "go"
        case .google, .yahoo, .search: return "search"
        case .join: return "join"
        case .next: return "next"
        case .route: return "route"
        case .send: return "send"
        case .done: return "done"
        case .continue: return "continue"
        case .emergencyCall: return "SOS"
        default: return nil
        }
    }

    // MARK: actions

    private func press() {
        if haptics && hasFullAccess { feedback.impactOccurred() }
        UIDevice.current.playInputClick()
    }

    private func insert(_ text: String) {
        if barMode != nil {
            barText += barMode == .emojiSearch ? text.lowercased() : text
            let before = state.shift
            state.typedCharacter()
            if state.shift != before { refresh() }
            return barTextChanged()
        }
        settleCorrection()
        notice = nil
        freshClip = nil // typing on: the paste offer goes away
        if TextOps.endsWord(text) { finishWord(text) }
        if TextOps.shouldRemoveSpace(before: text, contextBefore: textDocumentProxy.documentContextBeforeInput, addedByKeyboard: spaceAddedByKeyboard) {
            textDocumentProxy.deleteBackward()
        }
        spaceAddedByKeyboard = false
        textDocumentProxy.insertText(text)
        lastSpaceAt = nil
        let before = state.shift
        state.typedCharacter()
        if state.shift != before { refresh() } else { scheduleSuggestions() }
    }

    private func handle(_ kind: KeyKind) {
        if kind != .shift, kind != .language { notice = nil }
        switch kind {
        case .space where barMode != nil:
            barText += " "
            state.typedSpaceOrReturn()
            barTextChanged()
        case .returnKey where barMode != nil:
            if barMode == .translate { insertTranslation() }
            barMode = nil
        case .space:
            let now = CACurrentMediaTime()
            if TextOps.shouldInsertPeriod(contextBefore: textDocumentProxy.documentContextBeforeInput, lastSpaceAt: lastSpaceAt, now: now) {
                textDocumentProxy.deleteBackward()
                textDocumentProxy.insertText(". ")
                lastSpaceAt = nil
                settleCorrection()
            } else {
                settleCorrection()
                finishWord(" ")
                textDocumentProxy.insertText(" ")
                lastSpaceAt = now
            }
            spaceAddedByKeyboard = false
            state.typedSpaceOrReturn()
        case .returnKey:
            settleCorrection()
            finishWord("\n")
            lastCorrection = nil // many apps send the message on return: nothing left to undo
            textDocumentProxy.insertText("\n")
            lastSpaceAt = nil
            state.typedSpaceOrReturn()
        case .shift:
            state.tapShift(at: CACurrentMediaTime())
        case .pageNumbers:
            state.page = .numbers
        case .pageSymbols:
            state.page = .symbols
        case .pageLetters:
            state.page = .letters
        case .language:
            languageMode = languageMode.next
            WordStore.defaults.set(languageMode.rawValue, forKey: SettingsKey.languageMode)
            applyLanguage()
            if barMode == .translate { barTextChanged() } // language key flips the direction
        case .emoji:
            barMode = nil
            // Apple's emoji keyboard: the next keyboard in Settings, its ABC key comes back here
            guard klawaEmoji else { return advanceToNextInputMode() }
            showEmoji()
            return
        case .character, .backspace, .globe:
            return
        }
        refresh()
    }

    private func backspace(_ unit: BackspaceUnit) {
        lastSpaceAt = nil
        if barMode != nil {
            if unit == .word {
                barText.removeLast(min(barText.count, TextOps.wordDeleteCount(contextBefore: barText)))
            } else if !barText.isEmpty {
                barText.removeLast()
            }
            return barTextChanged()
        }
        notice = nil
        spaceAddedByKeyboard = false
        // right after an autocorrection: put back what was typed
        if unit == .character, let c = lastCorrection,
           (textDocumentProxy.documentContextBeforeInput ?? "").hasSuffix(c.corrected + c.after) {
            for _ in 0..<(c.corrected + c.after).count { textDocumentProxy.deleteBackward() }
            textDocumentProxy.insertText(c.original)
            putBack = c.original
            lastCorrection = nil
            if !c.byRule { countUndo(c.original, corrected: c.corrected) } // own replacements are removed in the app
            scheduleSuggestions()
            return
        }
        lastCorrection = nil
        defer { scheduleSuggestions() }
        let count = unit == .word ? max(1, TextOps.wordDeleteCount(contextBefore: textDocumentProxy.documentContextBeforeInput)) : 1
        for _ in 0..<count { textDocumentProxy.deleteBackward() }
    }

    private func moveCursor(_ steps: Int) {
        let offset = TextOps.cursorOffset(step: steps,
                                          contextBefore: textDocumentProxy.documentContextBeforeInput,
                                          contextAfter: textDocumentProxy.documentContextAfterInput)
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
    }

    // MARK: emoji

    private func showEmoji() {
        let panel = EmojiPanel(recents: UserDefaults.standard.stringArray(forKey: Self.recentsKey) ?? [])
        panel.onEmoji = { [weak self] in self?.insertEmoji($0) }
        panel.onBackspace = { [weak self] in
            self?.textDocumentProxy.deleteBackward()
            self?.scheduleSuggestions()
        }
        panel.onClose = { [weak self] in self?.hideEmoji() }
        panel.onSearch = { [weak self] in self?.openSearch() }
        hideEmoji()
        show(panel)
        emojiPanel = panel
    }

    private func insertEmoji(_ emoji: String) {
        press()
        lastCorrection = nil
        textDocumentProxy.insertText(emoji)
        let recents = UserDefaults.standard.stringArray(forKey: Self.recentsKey) ?? []
        UserDefaults.standard.set(EmojiCatalog.addRecent(emoji, to: recents), forKey: Self.recentsKey)
        scheduleSuggestions()
    }

    private func openSearch() {
        hideEmoji()
        barMode = .emojiSearch
        barText = ""
        state.page = .letters
        refresh()
    }

    private func closeSearch() {
        barMode = nil
        refresh()
    }

    // MARK: translator

    private func openTranslate() {
        hideEmoji()
        barMode = .translate
        barText = ""
        translation = ""
        translationFailed = false
        state.page = .letters
        refresh()
    }

    private func barTextChanged() {
        if barMode == .translate {
            translator.translate(barText, from: languageMode) { [weak self] result in
                guard let self, self.barMode == .translate else { return }
                switch result {
                case .success(let text):
                    self.translation = text
                    self.translationFailed = false
                case .failure:
                    self.translation = ""
                    self.translationFailed = true
                }
                self.scheduleSuggestions()
            }
        }
        scheduleSuggestions()
    }

    private func insertTranslation() {
        guard !translation.isEmpty else { return }
        press()
        textDocumentProxy.insertText(translation)
    }

    // MARK: clipboard

    /// Records a new copy. Skips what password managers mark as secret.
    private func captureClipboard() {
        guard hasFullAccess else { return }
        let pb = UIPasteboard.general
        let last = UserDefaults.standard.object(forKey: Self.clipboardChangeKey) as? Int
        guard pb.changeCount != last else { return }
        UserDefaults.standard.set(pb.changeCount, forKey: Self.clipboardChangeKey)
        let secret = pb.types.contains { type in
            ["Concealed", "Transient", "AutoGenerated"].contains { type == "org.nspasteboard.\($0)Type" }
        }
        guard last != nil, !secret, pb.hasStrings, let text = pb.string else { return }
        clipboard.add(text, at: Date())
        saveClipboard()
        freshClip = text
        scheduleSuggestions()
    }

    private func saveClipboard() {
        if let data = try? JSONEncoder().encode(clipboard) { UserDefaults.standard.set(data, forKey: Self.clipboardKey) }
    }

    private func showClipboard() {
        hideEmoji()
        barMode = nil
        clipboard.expire(now: Date())
        let panel = ClipboardPanel(history: clipboard, fullAccess: hasFullAccess)
        panel.onPaste = { [weak self] text in
            self?.press()
            self?.textDocumentProxy.insertText(text)
            self?.freshClip = nil
        }
        panel.onBackspace = { [weak self] in self?.textDocumentProxy.deleteBackward() }
        panel.onClose = { [weak self] in
            self?.hideEmoji()
            self?.refresh()
        }
        panel.onChange = { [weak self] history in
            self?.clipboard = history
            self?.saveClipboard()
        }
        show(panel)
        clipboardPanel = panel
    }

    private func showSnippets() {
        hideEmoji()
        barMode = nil
        let panel = SnippetsPanel(fullAccess: hasFullAccess)
        panel.onInsert = { [weak self] text in
            self?.press()
            self?.textDocumentProxy.insertText(text)
        }
        panel.onBackspace = { [weak self] in self?.textDocumentProxy.deleteBackward() }
        panel.onClose = { [weak self] in
            self?.hideEmoji()
            self?.refresh()
        }
        show(panel)
        snippetsPanel = panel
    }

    private func show(_ panel: UIView) {
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.topAnchor.constraint(equalTo: keyboard.topAnchor),
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        keyboard.isHidden = true
    }

    /// Back to the keys from the emoji, clipboard or snippets panel.
    private func hideEmoji() {
        emojiPanel?.removeFromSuperview()
        emojiPanel = nil
        clipboardPanel?.removeFromSuperview()
        clipboardPanel = nil
        snippetsPanel?.removeFromSuperview()
        snippetsPanel = nil
        keyboard.isHidden = false
    }
}
