import SwiftUI
import KlawaCore

/// The keyboard's own dictionary, read from the extension inside this app, so the app gives the same answers.
@MainActor
final class WordChecker: ObservableObject {
    @Published private(set) var suggester: Suggester?

    func load() async {
        guard suggester == nil else { return }
        let layout = WordStore.defaults.string(forKey: SettingsKey.layout).flatMap(LayoutName.init(rawValue:)) ?? .qwerty
        suggester = await Task.detached(priority: .userInitiated) {
            Bundle.main.builtInPlugInsURL.map { $0.appendingPathComponent("KlawaKeyboard.appex/words.txt") }
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                .map { Suggester(lexicon: Lexicon(text: $0), layout: layout) }
        }.value
    }
}

/// A word drawn as a key of the keyboard.
struct Keycap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 17, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(uiColor: KeycapStyle.fill))
                    .shadow(color: .black.opacity(0.28), radius: 0, y: 1)
                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
            }
    }
}

private enum KeycapStyle {
    static let fill = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.36, alpha: 1) : .white }
}

/// "ill" -> "I'll", the second word crossed out when that change is switched off.
private struct ChangeLabel: View {
    let typed: String
    let corrected: String?
    var off = false

    var body: some View {
        HStack(spacing: 8) {
            Keycap(text: typed).alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            if let corrected {
                Image(systemName: "arrow.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                Text(corrected).strikethrough(off).foregroundStyle(off ? .secondary : .primary).lineLimit(1)
            }
        }
    }
}

// MARK: words autocorrect leaves alone

struct KeptWordsView: View {
    @StateObject private var checker = WordChecker()
    @State private var kept = WordStore.kept
    @State private var checked = ""
    @State private var misspellings = WordStore.misspellings
    @State private var filter = ""
    @State private var removed: KeptWords.Entry?
    @State private var confirmClear = false
    @Environment(\.scenePhase) private var phase

    private var words: [KeptWords.Entry] {
        let f = Lexicon.fold(filter.trimmingCharacters(in: .whitespaces))
        return kept.blocked.filter { f.isEmpty || Lexicon.fold($0.typed).contains(f) || Lexicon.fold($0.corrected ?? "").contains(f) }
    }

    var body: some View {
        List {
            Section {
                TextField("Wpisz słowo, np. ill", text: $checked)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("check")
                if let verdict { VerdictRow(verdict: verdict, onKeep: keep, onCorrect: correctAgain, onMisspelled: markMisspelled) }
            } header: {
                Text("Sprawdź słowo")
            } footer: {
                Text("Pokazuje, co autokorekta zrobi ze słowem i dlaczego.")
            }

            Section {
                ForEach(words) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            ChangeLabel(typed: entry.typed, corrected: entry.corrected, off: true)
                            Text(entry.corrected == nil ? "Dodane ręcznie" : "Od \(entry.date.formatted(.dateTime.day().month().year().locale(Locale(identifier: "pl"))))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        Button("Poprawiaj") { correctAgain(entry.typed) }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                            .accessibilityLabel("Poprawiaj znowu \(entry.typed)")
                    }
                    .padding(.vertical, 2)
                    .swipeActions { Button("Usuń", role: .destructive) { correctAgain(entry.typed) } }
                }
                if words.isEmpty { empty }
            } header: {
                Text(kept.blocked.isEmpty ? "Niepoprawiane" : "Niepoprawiane: \(kept.blocked.count)")
            } footer: {
                if !kept.blocked.isEmpty {
                    Text("Słowo trafia tu, gdy dwa razy z rzędu cofniesz jego poprawkę. „Poprawiaj” zdejmuje je z listy.")
                }
            }
        }
        .navigationTitle("Niepoprawiane słowa")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter, prompt: "Szukaj na liście")
        .toolbar {
            Menu {
                Button("Usuń wszystkie z listy", systemImage: "trash", role: .destructive) { confirmClear = true }
                    .disabled(kept.blocked.isEmpty)
            } label: {
                Image(systemName: "ellipsis.circle").accessibilityLabel("Więcej")
            }
        }
        .confirmationDialog("Usunąć wszystkie słowa z listy?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Usuń wszystkie", role: .destructive) { change { $0 = KeptWords() } }
        } message: {
            Text("Autokorekta znów będzie je zmieniać.")
        }
        .safeAreaInset(edge: .bottom) {
            if let removed { UndoToast(text: "„\(removed.typed)” znów będzie poprawiane", undo: putBack) }
        }
        .animation(.snappy(duration: 0.25), value: kept)
        .animation(.snappy(duration: 0.25), value: removed)
        .task { await checker.load() }
        .task(id: removed) {
            guard removed != nil, (try? await Task.sleep(for: .seconds(5))) != nil else { return }
            removed = nil
        }
        .onChange(of: phase) { _, new in if new == .active { kept = WordStore.kept } }
    }

    @ViewBuilder private var empty: some View {
        if !filter.isEmpty {
            Text("Nie ma takiego słowa na liście.").foregroundStyle(.secondary)
        } else {
            ContentUnavailableView {
                Label("Pusta lista", systemImage: "checkmark.circle")
            } description: {
                Text(WordStore.migrated ? "Gdy dwa razy z rzędu cofniesz tę samą poprawkę, słowo pojawi się tutaj."
                     : "Otwórz raz klawiaturę Klawa w dowolnej apce, a wczytają się tu słowa zapamiętane wcześniej.")
            }
        }
    }

    // MARK: checking

    private var verdict: Verdict? {
        let word = checked.trimmingCharacters(in: .whitespaces)
        guard !word.isEmpty, !word.contains(" "), var suggester = checker.suggester else { return nil }
        suggester.misspellings = misspellings
        let language = WordStore.defaults.string(forKey: SettingsKey.languageMode).flatMap(LanguageMode.init(rawValue:)) ?? .pl
        let own = CustomWords.load(), rules = WordStore.replacements
        func fix(_ k: KeptWords) -> String? {
            suggester.suggest(typed: word, previous: nil, language: language, user: UserWords(), custom: own, kept: k, rules: rules).autocorrect
        }
        if let rule = fix(kept), rules[word.lowercased()] != nil { return Verdict(typed: word, corrected: rule, reason: .replacement) }
        if kept.blocks(word) { return Verdict(typed: word, corrected: fix(KeptWords()) ?? kept.entry(word)?.corrected, reason: .kept) }
        if let f = fix(kept) { return Verdict(typed: word, corrected: f, reason: .corrected) }
        if own.contains(where: { $0.lowercased() == word.lowercased() }) { return Verdict(typed: word, corrected: nil, reason: .own) }
        guard suggester.isKnown(word) else { return Verdict(typed: word, corrected: nil, reason: .unknown) }
        // in the dictionary: is there something it would become if the owner says it is a misspelling?
        suggester.misspellings.insert(word.lowercased())
        return Verdict(typed: word, corrected: nil, reason: .dictionary, ifMisspelled: fix(kept))
    }

    private func markMisspelled(_ word: String) {
        misspellings.insert(word.lowercased())
        WordStore.misspellings = misspellings
    }

    private func change(_ edit: (inout KeptWords) -> Void) {
        var k = WordStore.kept // the keyboard may have added words meanwhile
        edit(&k)
        WordStore.kept = k
        kept = k
    }

    private func keep(_ v: Verdict) { change { $0.add(v.typed, corrected: v.corrected, at: Date()) } }

    private func correctAgain(_ word: String) {
        removed = kept.entry(word)
        change { $0.forget(word) }
    }

    private func putBack() {
        guard let entry = removed else { return }
        change { $0.add(entry.typed, corrected: entry.corrected, at: entry.date) }
        removed = nil
    }
}

struct Verdict: Equatable {
    enum Reason { case corrected, kept, replacement, own, dictionary, unknown }
    let typed: String
    let corrected: String?
    let reason: Reason
    var ifMisspelled: String?

    var explanation: String {
        switch reason {
        case .corrected: return "Po spacji zostanie poprawione."
        case .kept: return "Zostaje bez zmian, bo jest na liście niżej."
        case .replacement: return "Zmieni się według Twojej listy zamian."
        case .own: return "Zostaje bez zmian, bo jest w Moich słowach."
        case .dictionary: return "Zostaje bez zmian, bo jest w słowniku."
        case .unknown: return "Zostaje bez zmian: nie ma go w słowniku i nie widać pasującej poprawki."
        }
    }
}

private struct VerdictRow: View {
    let verdict: Verdict
    let onKeep: (Verdict) -> Void
    let onCorrect: (String) -> Void
    let onMisspelled: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ChangeLabel(typed: verdict.typed, corrected: verdict.corrected, off: verdict.reason == .kept)
            Text(verdict.explanation).font(.subheadline).foregroundStyle(.secondary)
            switch verdict.reason {
            case .corrected: Button("Nie poprawiaj tego słowa") { onKeep(verdict) }.font(.subheadline)
            case .kept: Button("Poprawiaj znowu") { onCorrect(verdict.typed) }.font(.subheadline)
            case .dictionary:
                if let better = verdict.ifMisspelled {
                    Button("To literówka, poprawiaj na „\(better)”") { onMisspelled(verdict.typed) }.font(.subheadline)
                }
            default: EmptyView()
            }
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
    }
}

private struct UndoToast: View {
    let text: String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(text).font(.subheadline).lineLimit(2)
            Spacer(minLength: 8)
            Button("Cofnij", action: undo).font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: own replacements

struct ReplacementsView: View {
    @State private var rules = WordStore.replacements
    @State private var typed = ""
    @State private var text = ""
    @FocusState private var focus: Field?
    private enum Field { case typed, text }

    private var key: String { typed.trimmingCharacters(in: .whitespaces).lowercased() }
    private var value: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { !key.isEmpty && key.allSatisfy { $0.isLetter || $0 == "'" } && !value.isEmpty && value != key }

    var body: some View {
        List {
            Section {
                TextField("Skrót, np. zw", text: $typed)
                    .textInputAutocapitalization(.never)
                    .focused($focus, equals: .typed)
                    .submitLabel(.next)
                    .onSubmit { focus = .text }
                TextField("Zamień na, np. zaraz wracam", text: $text)
                    .textInputAutocapitalization(.never)
                    .focused($focus, equals: .text)
                    .onSubmit(add)
                Button(rules[key] == nil ? "Dodaj" : "Zmień", action: add).disabled(!valid)
            } footer: {
                Text(key.isEmpty || key.allSatisfy { $0.isLetter || $0 == "'" } ? "Skrót zamieni się po spacji albo znaku interpunkcyjnym. Backspace zaraz po zamianie przywraca to, co było wpisane."
                     : "Skrót może mieć tylko litery.")
            }
            Section {
                ForEach(rules.keys.sorted(), id: \.self) { k in
                    ChangeLabel(typed: k, corrected: rules[k])
                }
                .onDelete { offsets in
                    let keys = rules.keys.sorted()
                    for i in offsets { rules[keys[i]] = nil }
                }
                if rules.isEmpty { Text("Nie masz jeszcze własnych zamian.").foregroundStyle(.secondary) }
            } header: {
                Text("Twoje zamiany")
            } footer: {
                Text("Działają też zamiany z iPhone'a: Settings → General → Keyboard → Text Replacement.")
            }
        }
        .autocorrectionDisabled()
        .navigationTitle("Zamiany")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: rules) { _, new in WordStore.replacements = new }
    }

    private func add() {
        guard valid else { return }
        rules[key] = value
        typed = ""
        text = ""
        focus = .typed
    }
}

// MARK: misspellings in the dictionary

/// The owner decides which dictionary words are misspellings; nothing is marked by itself.
struct MisspellingsView: View {
    private struct Item: Identifiable {
        let word: String, better: String
        var id: String { word }
    }

    private static let suspects: [Item] = {
        let text = Bundle.main.url(forResource: "typos", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        return text.split(separator: "\n").compactMap { line in
            let p = line.split(separator: "\t").map(String.init)
            return p.count == 3 ? Item(word: p[0], better: p[2]) : nil
        }
    }()

    @State private var marked = WordStore.misspellings
    @State private var filter = ""

    /// Suggested ones plus those marked by hand under "Sprawdź słowo".
    private var items: [Item] {
        let known = Set(Self.suspects.map(\.word))
        let all = marked.filter { !known.contains($0) }.sorted().map { Item(word: $0, better: "") } + Self.suspects
        let f = Lexicon.fold(filter.trimmingCharacters(in: .whitespaces))
        return f.isEmpty ? all : all.filter { Lexicon.fold($0.word).contains(f) || Lexicon.fold($0.better).contains(f) }
    }

    var body: some View {
        List {
            Section {
                ForEach(items) { item in
                    let on = marked.contains(item.word)
                    Button {
                        if on { marked.remove(item.word) } else { marked.insert(item.word) }
                    } label: {
                        HStack {
                            ChangeLabel(typed: item.word, corrected: item.better.isEmpty ? nil : item.better, off: false)
                                .opacity(on ? 1 : 0.7)
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            } header: {
                Text("Zaznaczone: \(marked.count)")
            } footer: {
                Text("Słownik powstał z napisów filmowych i ma w sobie literówki, które klawiatura uważa za poprawne słowa. Zaznacz te, które ma poprawiać. Bez zaznaczenia nic się nie zmienia.")
            }
        }
        .navigationTitle("Literówki")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter, prompt: "Szukaj")
        .toolbar {
            Button(marked.isEmpty ? "Zaznacz wszystkie" : "Odznacz wszystkie") {
                marked = marked.isEmpty ? Set(Self.suspects.map(\.word)) : []
            }
        }
        .onChange(of: marked) { _, new in WordStore.misspellings = new }
    }
}

// MARK: learned words

struct LearnedWordsView: View {
    private struct Item: Identifiable, Equatable {
        let word: String
        let uses: Int
        var id: String { word }
    }

    @StateObject private var checker = WordChecker()
    @State private var items: [Item]?
    @State private var filter = ""

    var body: some View {
        List {
            Section {
                if let items {
                    let f = Lexicon.fold(filter)
                    ForEach(items.filter { f.isEmpty || Lexicon.fold($0.word).contains(f) }) { item in
                        HStack {
                            Keycap(text: item.word).alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                            Spacer()
                            Text("\(item.uses)×").foregroundStyle(.secondary).monospacedDigit()
                        }
                        .swipeActions { Button("Usuń", role: .destructive) { remove(item) } }
                    }
                    if items.isEmpty { Text("Jeszcze niczego się nie nauczyła.").foregroundStyle(.secondary) }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            } footer: {
                Text("Słowa spoza słownika, których używasz co najmniej dwa razy. Klawiatura je podpowiada. Przesuń w lewo, żeby o którymś zapomniała.")
            }
        }
        .navigationTitle("Nauczone słowa")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter, prompt: "Szukaj")
        .animation(.snappy(duration: 0.25), value: items)
        .task {
            await checker.load()
            let kept = WordStore.kept
            items = (checker.suggester?.learnedWords(WordStore.userWords) ?? []).filter { !kept.blocks($0.word) }.map { Item(word: $0.word, uses: $0.uses) }
        }
    }

    private func remove(_ item: Item) {
        WordStore.forgetLearned(item.word)
        items?.removeAll { $0 == item }
    }
}
