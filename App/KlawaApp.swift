import SwiftUI
import KlawaCore
import Translation

@main
struct KlawaApp: App {
    #if DEBUG
    init() { DemoData.seedIfAsked() }
    #endif

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let scenario = FieldTestView.requested { FieldTestView(scenario: scenario) } else { ContentView() }
            #else
            ContentView()
            #endif
        }
    }
}

struct ContentView: View {
    @AppStorage(SettingsKey.layout, store: AppGroup.defaults) private var layout = LayoutName.qwerty
    @AppStorage(SettingsKey.haptics, store: AppGroup.defaults) private var haptics = true
    @AppStorage(SettingsKey.autocorrect, store: AppGroup.defaults) private var autocorrect = true
    @AppStorage(SettingsKey.keyPopup, store: AppGroup.defaults) private var keyPopup = false
    @AppStorage(SettingsKey.klawaEmoji, store: AppGroup.defaults) private var klawaEmoji = false
    @State private var counts = (kept: 0, rules: 0, own: 0)
    @Environment(\.scenePhase) private var phase

    private func count() {
        counts = (WordStore.kept.blocked.count, WordStore.replacements.count, CustomWords.load().count)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Włączanie") {
                    Text("1. Settings → General → Keyboard → Keyboards → Add New Keyboard → Klawa")
                    Text("2. Stuknij „Klawa” → włącz „Allow Full Access”")
                    Text("3. W dowolnej apce przełącz globusem na Klawę")
                }
                Section {
                    Picker("Układ", selection: $layout) {
                        Text("QWERTY").tag(LayoutName.qwerty)
                        Text("Colemak").tag(LayoutName.colemak)
                    }
                    Toggle("Wibracje", isOn: $haptics)
                    Toggle("Autokorekta", isOn: $autocorrect)
                    Toggle("Powiększona litera nad klawiszem", isOn: $keyPopup)
                    Toggle("Własne emoji Klawy zamiast emoji Apple", isOn: $klawaEmoji)
                } header: {
                    Text("Ustawienia")
                } footer: {
                    Text("Zmiany działają od następnego otwarcia klawiatury. Układ zmienisz też przyciskiem Q C na pasku nad klawiszami.")
                }
                Section {
                    NavigationLink { KeptWordsView() } label: { LabeledContent("Niepoprawiane słowa", value: "\(counts.kept)") }
                    NavigationLink { ReplacementsView() } label: { LabeledContent("Zamiany", value: "\(counts.rules)") }
                    NavigationLink { CustomWordsView() } label: { LabeledContent("Moje słowa", value: "\(counts.own)") }
                    NavigationLink("Nauczone słowa") { LearnedWordsView() }
                    NavigationLink("Literówki w słowniku") { MisspellingsView() }
                } header: {
                    Text("Autokorekta i słowa")
                } footer: {
                    Text("Niepoprawiane: słowa, których poprawkę cofasz. Zamiany: skróty, które rozwijają się w tekst. Moje słowa: imiona i nazwy, które klawiatura ma znać.")
                }
                Section {
                    NavigationLink("Szybkie teksty") { SnippetsView() }
                } footer: {
                    Text("Maile, strony i inne teksty w kategoriach. W klawiaturze: ikona dymka obok schowka.")
                }
                Section {
                    if #available(iOS 18.0, *) {
                        TranslationDownload()
                    }
                } header: {
                    Text("Tłumacz")
                } footer: {
                    Text("Tłumaczy na telefonie, bez internetu. W klawiaturze: ikona tłumacza w pasku, kierunek zmienia klawisz PL/EN, stuknięcie w tłumaczenie albo return je wstawia.")
                }
                Section("Status") {
                    LabeledContent("Wspólny folder", value: AppGroup.containerURL == nil ? "BRAK" : "ok")
                    if let expires = AppGroup.expires {
                        LabeledContent("Działa do", value: expires.formatted(.dateTime.weekday(.wide).day().month().hour().minute().locale(Locale(identifier: "pl"))))
                    }
                }
            }
            .navigationTitle("Klawa")
            .onAppear(perform: count)
            .onChange(of: phase) { _, new in if new == .active { count() } }
        }
    }
}

struct SnippetsView: View {
    @State private var categories = Snippets.load()
    @State private var newCategory = ""

    var body: some View {
        List {
            Section {
                ForEach($categories) { $category in
                    NavigationLink {
                        CategoryView(category: $category)
                    } label: {
                        LabeledContent(category.name, value: "\(category.items.count)")
                    }
                }
                .onDelete { categories.remove(atOffsets: $0) }
                .onMove { categories.move(fromOffsets: $0, toOffset: $1) }
            }
            Section {
                HStack {
                    TextField("Nowa kategoria", text: $newCategory)
                    Button("Dodaj") {
                        categories.append(SnippetCategory(name: newCategory.trimmingCharacters(in: .whitespaces)))
                        newCategory = ""
                    }
                    .disabled(newCategory.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .navigationTitle("Szybkie teksty")
        .toolbar { EditButton() }
        .onChange(of: categories) { _, new in Snippets.save(new) }
    }
}

struct CategoryView: View {
    @Binding var category: SnippetCategory
    @State private var newItem = ""

    var body: some View {
        List {
            Section("Nazwa") {
                TextField("Nazwa", text: $category.name)
            }
            Section {
                ForEach($category.items) { $item in
                    TextField("Tekst", text: $item.text, axis: .vertical)
                }
                .onDelete { category.items.remove(atOffsets: $0) }
                .onMove { category.items.move(fromOffsets: $0, toOffset: $1) }
                HStack {
                    TextField("Nowy tekst, np. adres e-mail", text: $newItem, axis: .vertical)
                    Button("Dodaj") {
                        category.items.append(Snippet(text: newItem))
                        newItem = ""
                    }
                    .disabled(newItem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } header: {
                Text("Teksty")
            } footer: {
                Text("Przesuń w lewo, żeby usunąć. Zmiany widać po ponownym otwarciu klawiatury.")
            }
        }
        .navigationTitle(category.name)
        .toolbar { EditButton() }
    }
}

struct CustomWordsView: View {
    @State private var words = CustomWords.load()
    @State private var newWord = ""

    var body: some View {
        List {
            Section {
                ForEach(words, id: \.self) { Text($0) }
                    .onDelete { words.remove(atOffsets: $0) }
                HStack {
                    TextField("Np. imię, z wielką literą", text: $newWord)
                        .autocorrectionDisabled()
                    Button("Dodaj") {
                        let w = newWord.trimmingCharacters(in: .whitespaces)
                        if !words.contains(w) { words.append(w) }
                        newWord = ""
                    }
                    .disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("Klawiatura podpowiada te słowa, poprawia na nie literówki i wielką literę, i nigdy ich nie zmienia. "
                     + "Dyktowania Apple klawiatura nie zmieni; imię lepiej rozpoznaje, gdy jest w twojej wizytówce w Kontaktach.")
            }
        }
        .navigationTitle("Moje słowa")
        .onChange(of: words) { _, new in CustomWords.save(new) }
    }
}

/// Asks iOS to download Polish and English for on-device translation (the keyboard cannot show that prompt).
@available(iOS 18.0, *)
struct TranslationDownload: View {
    @State private var config: TranslationSession.Configuration?
    @State private var status = ""
    private let pl = Locale.Language(identifier: "pl")
    private let en = Locale.Language(identifier: "en")

    var body: some View {
        Button("Pobierz polski i angielski") {
            if config == nil { config = .init(source: pl, target: en) } else { config?.invalidate() }
        }
        .translationTask(config) { session in
            do {
                try await session.prepareTranslation()
                status = "Języki pobrane, tłumacz gotowy."
            } catch {
                status = "Nie udało się: \(error.localizedDescription)"
            }
        }
        .task {
            if await LanguageAvailability().status(from: pl, to: en) == .installed { status = "Języki pobrane, tłumacz gotowy." }
        }
        if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
    }
}
