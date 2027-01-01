import Foundation

final class History {
    struct Entry {
        let text: String
        let compound: Bool
    }
    private struct Group {
        let reading: String
        var values: [Entry]
    }
    private static let perReadingLimit = 5
    private let store: UserDefaults?
    static let defaultLimit = 512
    private var save = true
    var onChange: (() -> Void)?
    private var revision = 0
    private func changed() {
        revision += 1
        onChange?()
    }

    private var limit = History.defaultLimit
    private lazy var entries = load()

    init(store: UserDefaults? = nil) { self.store = store }

    func configure(save: Bool, limit: Int) {
        defer { changed() }
        guard save != self.save || limit != self.limit else { return }
        let changedStore = save != self.save
        self.save = save
        self.limit = limit
        if changedStore { entries = load(); return }
        trim()
    }

    private func trim() {
        if entries.count > limit { entries.removeSubrange(limit...) }
    }

    // Keep the existing row format. Both readings and their values are newest first.
    private func load() -> [Group] {
        guard save else { return [] }
        return groups(from: savedRows, limit: limit)
    }

    private var savedRows: [[String]] {
        store?.array(forKey: "Choices") as? [[String]] ?? []
    }

    private func groups(from saved: [[String]], limit: Int) -> [Group] {
        var groups = [Group]()
        var indices = [String: Int]()
        for row in saved where row.count == 2 || (row.count == 3 && row[2] == "compound") {
            let key = row[0]
            if indices[key] == nil, groups.count < limit {
                indices[key] = groups.count
                groups.append(Group(reading: key, values: []))
            }
            guard let i = indices[key], groups[i].values.count < Self.perReadingLimit,
                  !groups[i].values.contains(where: { $0.text == row[1] }) else { continue }
            groups[i].values.append(Entry(text: row[1], compound: row.count == 3))
        }
        return groups
    }

    func choices(_ key: String) -> [Entry] {
        entries.first { $0.reading == key }?.values ?? []
    }
    func choice(_ key: String) -> String? { choices(key).first?.text }

    func learn(_ key: String, _ value: String, compound: Bool = false) {
        guard !key.isEmpty, key.count <= 32 else { return }
        if key == value {
            guard key.allSatisfy({ ("ぁ"..."ゖ").contains($0) || $0 == "ー" }),
                  key.contains(where: { $0 != "ー" }) else { return }
        }
        var group = Group(reading: key, values: [])
        if let i = entries.firstIndex(where: { $0.reading == key }) {
            group = entries.remove(at: i)
        }
        var keepWhole = compound
        if let i = group.values.firstIndex(where: { $0.text == value }) {
            let previous = group.values.remove(at: i)
            keepWhole = keepWhole || previous.compound
        }
        group.values.insert(Entry(text: value, compound: keepWhole), at: 0)
        if group.values.count > Self.perReadingLimit { group.values.removeLast() }
        entries.insert(group, at: 0)
        trim()
        if save, let store {
            let rows = entries.flatMap { group in
                group.values.map { $0.compound ? [group.reading, $0.text, "compound"] : [group.reading, $0.text] }
            }
            store.set(rows, forKey: "Choices")
        }
        changed()
    }

    struct Row: Identifiable {
        struct ID: Hashable {
            let reading: String
            let text: String
        }
        let id: ID
        let compound: Bool
        let active: Bool
    }

    struct Snapshot {
        fileprivate let revision: Int
        fileprivate let saved: [[String]]?
        let rows: [Row]
        let readingCount: Int
        var persistent: Bool { saved != nil }

        func filtered(by query: String) -> (rows: [Row], hiddenCounts: [String: Int]) {
            guard !query.isEmpty else { return (rows, [:]) }
            var hidden: [String: Int] = [:]
            let visible = rows.filter { row in
                if row.id.reading.contains(query) || row.id.text.contains(query) { return true }
                hidden[row.id.reading, default: 0] += 1
                return false
            }
            return (visible, hidden)
        }
    }

    func snapshot() -> Snapshot {
        // A lower history_limit trims memory before the next write trims Choices.
        let saved = save && store != nil ? savedRows : nil
        let all = saved.map { groups(from: $0, limit: .max) } ?? entries
        let active = Set(entries.map(\.reading))
        let rows = all.flatMap { group in
            group.values.map {
                Row(id: .init(reading: group.reading, text: $0.text),
                    compound: $0.compound, active: active.contains(group.reading))
            }
        }
        return Snapshot(revision: revision, saved: saved, rows: rows, readingCount: all.count)
    }

    enum Deletion {
        case entry(Row.ID)
        case reading(String)
        case all

        func matches(_ id: Row.ID) -> Bool {
            switch self {
            case .entry(let key): return key == id
            case .reading(let key): return key == id.reading
            case .all: return true
            }
        }
    }

    // Reject stale deletions even if a re-learn produced identical rows.
    func delete(_ target: Deletion, from snapshot: Snapshot) -> Bool {
        guard revision == snapshot.revision,
              snapshot.rows.contains(where: { target.matches($0.id) }) else { return false }
        if let saved = snapshot.saved {
            guard save, let store, savedRows == saved else { return false }
            if case .all = target {
                store.removeObject(forKey: "Choices")
            } else {
                store.set(saved.filter { row in
                    row.count < 2 || !target.matches(.init(reading: row[0], text: row[1]))
                }, forKey: "Choices")
            }
        }
        entries = entries.compactMap { group in
            let remaining = group.values.filter { !target.matches(.init(reading: group.reading, text: $0.text)) }
            return remaining.isEmpty ? nil : Group(reading: group.reading, values: remaining)
        }
        changed()
        return true
    }
}
