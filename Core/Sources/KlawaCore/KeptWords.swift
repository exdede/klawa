import Foundation

/// Words autocorrect leaves alone because the owner put them back. One undo can be a slip, so a word is
/// kept only after two undos in a row; letting a correction stand in between starts the count again.
public struct KeptWords: Codable, Equatable {
    public struct Entry: Codable, Equatable, Identifiable {
        /// Lowercase.
        public var typed: String
        /// What autocorrect made of it; nil when the word was added by hand in the app.
        public var corrected: String?
        public var undone: Int
        public var date: Date
        public var id: String { typed }

        public init(typed: String, corrected: String?, undone: Int, date: Date) {
            self.typed = typed
            self.corrected = corrected
            self.undone = undone
            self.date = date
        }
    }

    public static let undosToKeep = 2
    static let pendingLimit = 200

    private var entries: [String: Entry] = [:]

    public init() {}

    public func blocks(_ word: String) -> Bool { (entries[word.lowercased()]?.undone ?? 0) >= Self.undosToKeep }

    public func entry(_ word: String) -> Entry? { entries[word.lowercased()] }

    /// Kept words, newest first.
    public var blocked: [Entry] {
        entries.values.filter { $0.undone >= Self.undosToKeep }.sorted { ($1.date, $0.typed) < ($0.date, $1.typed) }
    }

    /// Words undone once, still corrected.
    public var pendingCount: Int { entries.values.filter { $0.undone < Self.undosToKeep }.count }

    /// The owner put `typed` back. True when this undo is the one that makes the keyboard stop correcting it.
    @discardableResult
    public mutating func undo(_ typed: String, corrected: String, at date: Date) -> Bool {
        let key = typed.lowercased()
        guard !key.isEmpty, !blocks(key) else { return false }
        let undone = (entries[key]?.undone ?? 0) + 1
        entries[key] = Entry(typed: key, corrected: corrected, undone: undone, date: date)
        dropOldPending()
        return undone >= Self.undosToKeep
    }

    /// The correction was left in the text. True when that changed something.
    @discardableResult
    public mutating func accept(_ typed: String) -> Bool {
        let key = typed.lowercased()
        guard entries[key] != nil, !blocks(key) else { return false }
        entries[key] = nil
        return true
    }

    /// Never correct this word (typed into the app).
    public mutating func add(_ word: String, corrected: String? = nil, at date: Date) {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return }
        entries[key] = Entry(typed: key, corrected: corrected, undone: Self.undosToKeep, date: date)
    }

    /// Correct this word again. True when it was on the list.
    @discardableResult
    public mutating func forget(_ word: String) -> Bool { entries.removeValue(forKey: word.lowercased()) != nil }

    private mutating func dropOldPending() {
        let pending = entries.values.filter { $0.undone < Self.undosToKeep }
        guard pending.count > Self.pendingLimit else { return }
        for e in pending.sorted(by: { $0.date < $1.date }).prefix(pending.count - Self.pendingLimit) { entries[e.typed] = nil }
    }
}
