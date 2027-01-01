import Foundation
import KanaKanjiConverterModuleWithDefaultDictionary

enum Binding: Equatable {
    case action(Action), callback(Int), insert(String), commit(String)
}

// AzooKey keeps named tables globally. Reuse slots after the last
// composition referencing a configuration releases its table.
final class RomanTable {
    @MainActor private static var slots = [String: WeakSlot]()
    private struct WeakSlot { weak var owner: RomanTable? }
    private let table: InputTable
    init(_ rules: [String: String]) {
        var map = [[InputTable.KeyElement]: [InputTable.ValueElement]]()
        for (sequence, text) in rules {
            map[sequence.map { .piece(.character($0)) }] = text.map { .character($0) }
        }
        table = InputTable(tables: [.defaultRomanToKana, InputTable(baseMapping: map)], order: .lastInputWins)
    }

    @MainActor lazy var style: InputStyle = {
        let name = Self.slots.first { $0.value.owner == nil }?.key ?? "tanuime-\(Self.slots.count)"
        Self.slots[name] = WeakSlot(owner: self)
        InputStyleManager.registerInputStyle(table: table, for: name)
        return .mapped(id: .tableName(name))
    }()
}

struct Configuration {
    private(set) var romanTable: RomanTable?
    private var runtime: LuaRuntime?
    private var hasFilters = false
    private var hasProviders = false
    var pageSize = 9
    var history = true
    var saveHistory = true
    var historyLimit = History.defaultLimit
    var preview = true
    var symbols = [String: String]()
    private static let partsOfSpeech: [String: (CIDData, MIDData)] = [
        "一般名詞": (.一般名詞, .一般),
        "固有名詞": (.固有名詞, .一般),
        "人名一般": (.人名一般, .一般),
        "人名姓": (.人名姓, .人名姓),
        "人名名": (.人名名, .人名名),
        "固有名詞組織": (.固有名詞組織, .組織),
        "地名一般": (.地名一般, .一般),
        "数": (.数, .数),
        "記号": (.記号, .一般),
        "係助詞ハ": (.係助詞ハ, .一般),
        "助動詞デス基本形": (.助動詞デス基本形, .一般),
    ]

    private(set) var dictionaryEntries = [DicdataElement]()
    var words = [String: [Choice]]()
    private(set) var pins = [String: [(rank: Int, text: String)]]()
    private(set) var demotions = [String: Set<String>]()
    var bindings = [String: [String: Binding]]()

    init() {}

    init(file: URL, onLuaError: ((String) -> Void)? = nil) throws {
        let script = try String(contentsOf: file, encoding: .utf8)
        try self.init(script: script, directory: file.deletingLastPathComponent())
        runtime?.onFailure = onLuaError
    }

    init(script: String, directory: URL = Settings.url.deletingLastPathComponent()) throws {
        var importer = DictionaryImport(directory: directory)
        let lua = try LuaRuntime(script, directory: directory)
        runtime = lua
        var rules = [String: String]()
        for (index, row) in lua.rows.enumerated() {
            func invalid(_ message: String) -> ConfigError {
                lua.configurationError(at: index, message)
            }
            if row[0] == "provider" { hasProviders = true; continue }
            if row[0] == "filter" { hasFilters = true; continue }
            let key = row[1]
            switch row[0] {
            case "page_size":
                guard let size = Int(key), (1...9).contains(size) else { throw invalid("page_size を確認してください。") }
                pageSize = size
            case "history": history = key == "true"
            case "history_limit":
                guard let limit = Int(key), limit > 0 else { throw invalid("history_limit を確認してください。") }
                historyLimit = limit
            case "save_history": saveHistory = key == "true"
            case "preview": preview = key == "true"
            case "romaji":
                guard key.utf8.count <= 16, key.utf8.allSatisfy({ (97...122).contains($0) }) else {
                    throw invalid("ime.romaji のキーは小文字の英字 16 文字以内で指定してください。")
                }
                rules[key] = row[2]
            case "symbol":
                guard key.count == 1 else { throw invalid("ime.symbol のキーは 1 文字で指定してください。") }
                symbols[key] = row[2]
            case "word":
                if row.count == 4 {
                    let ruby = key.applyingTransform(.hiraganaToKatakana, reverse: false) ?? key
                    if let verb = VerbConjugation(rawValue: row[3]) {
                        do { dictionaryEntries += try verb.entries(word: row[2], ruby: ruby) }
                        catch { throw invalid("ime.word の動詞と活用の種類を確認してください。") }
                    } else if let (cid, mid) = Self.partsOfSpeech[row[3]] {
                        dictionaryEntries.append(DicdataElement(word: row[2], ruby: ruby, cid: cid.cid, mid: mid.mid, value: -5))
                    } else {
                        throw invalid("ime.word の品詞を確認してください。")
                    }
                }
                words[key, default: []].append(Choice(text: row[2], source: "user"))
            case "demote":
                guard pins[key]?.contains(where: { $0.text == row[2] }) != true,
                      demotions[key, default: []].insert(row[2]).inserted
                else { throw invalid("ime.demote の候補が重複しているか、ピン留めされています。") }
            case "pin":
                guard let rank = Int(row[3]), rank > 0, demotions[key]?.contains(row[2]) != true,
                      pins[key]?.contains(where: { $0.rank == rank || $0.text == row[2] }) != true
                else { throw invalid("ime.pin の順位、候補の重複、降格設定を確認してください。") }
                pins[key, default: []].append((rank, row[2]))
            case "dictionary":
                do { try importer.load(path: key, format: row[2], encoding: row[3], into: &words) }
                catch let error as DictionaryImport.Failure { throw invalid(error.message) }
                catch ConfigError.invalid { throw invalid("ime.import_dictionary の format を確認してください。") }
            case "notify": Notice.show(key)
            case "map", "callback":
                guard ["*", "idle", "composing", "converting", "kana"].contains(key) else { throw invalid("キー割り当ての入力状態を確認してください。") }
                let binding: Binding
                if row[0] == "callback", let id = Int(row[3]) {
                    binding = .callback(id)
                } else if let action = Action(rawValue: row[3]) {
                    binding = .action(action)
                } else { throw invalid("ime.map の操作名を確認してください。") }
                bindings[key, default: [:]][row[2].lowercased()] = binding
            default: throw invalid("不明な設定です。")
            }
        }
        pins = pins.mapValues { $0.sorted { $0.rank < $1.rank } }
        if !rules.isEmpty { romanTable = RomanTable(rules) }
    }

    func binding(_ state: String, _ key: String, context: @autoclosure () -> [String: Any] = [:]) -> Binding? {
        let binding = bindings[state]?[key] ?? bindings["*"]?[key]
        guard case .callback(let id) = binding else { return binding }
        guard let row = runtime?.call(id, context: context())?.first else { return nil }
        switch row[0] {
        case "insert": return .insert(row[1])
        case "commit": return .commit(row[1])
        default: return Action(rawValue: row[1]).map(Binding.action)
        }
    }

    func filter(_ choices: [Choice], preferred: String?, context: @autoclosure () -> [String: Any]) -> [Choice] {
        guard hasFilters else { return choices }
        var snapshot = context()
        snapshot["candidates"] = choices.map { choice -> [String: Any] in
            var item: [String: Any] = ["text": choice.text, "source": choice.source,
                                       "learn": choice.learn, "learned": choice.text == preferred]
            item["annotation"] = choice.annotation
            return item
        }
        guard let rows = runtime?.call(-1, context: snapshot) else { return choices }
        return rows.compactMap { row in
            guard let n = Int(row[1]), choices.indices.contains(n - 1) else { return nil }
            return choices[n - 1]
        }
    }

    func dynamic(_ context: @autoclosure () -> [String: Any]) -> [Choice] {
        guard hasProviders, let rows = runtime?.call(0, context: context()) else { return [] }
        return rows.map { Choice(text: $0[1], source: "lua", learn: $0[2] == "true", annotation: $0[3] == " " ? nil : $0[3]) }
    }
}

@MainActor
final class Settings {
    static let shared = Settings(onLuaError: Notice.showError)
    private let onLuaError: ((String) -> Void)?
    nonisolated static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/tanuime/init.lua")
    private let file: URL
    private let store: UserDefaults
    private var watcher: Task<Void, Never>?
    private var lastRead: Revision?
    var onAutomaticReload: (() -> Void)?
    var autoReload: Bool {
        get { watcher != nil }
        set {
            guard newValue != autoReload else { return }
            store.set(newValue, forKey: "AutoReload")
            if newValue {
                reload(url: file, automatic: true)
                startWatching()
            } else {
                watcher?.cancel()
                watcher = nil
            }
        }
    }

    // Atomic saves replace the inode. Check the path so creation and replacement
    // both work even if the configuration directory did not exist at launch.
    private struct Revision: Equatable {
        let inode: ino_t
        let seconds: time_t
        let nanos: Int
        let size: off_t

        init?(_ url: URL) {
            var info = stat()
            guard stat(url.path, &info) == 0 else { return nil }
            inode = info.st_ino
            seconds = info.st_mtimespec.tv_sec
            nanos = info.st_mtimespec.tv_nsec
            size = info.st_size
        }
    }

    private func startWatching() {
        watcher = Task { [weak self, file] in
            var pending: Revision?
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                let revision = Revision(file)
                defer { pending = revision }
                guard let revision, revision != lastRead, revision == pending else { continue }
                reload(url: file, automatic: true)
            }
        }
    }

    deinit { watcher?.cancel() }

    let history: History
    private var loaded = Configuration() {
        didSet { history.configure(save: loaded.saveHistory, limit: loaded.historyLimit) }
    }
    var disabled = false
    var current: Configuration {
        guard disabled else { return loaded }
        // Temporarily disabling Lua must not re-enable learning or persistence.
        var defaults = Configuration()
        defaults.history = loaded.history
        defaults.saveHistory = loaded.saveHistory
        defaults.historyLimit = loaded.historyLimit
        return defaults
    }
    private(set) var failure: String?
    var failed: Bool { failure != nil }

    init(url: URL = Settings.url, store: UserDefaults = .standard, onLuaError: ((String) -> Void)? = nil) {
        self.onLuaError = onLuaError
        self.file = url
        self.store = store
        history = History(store: store)
        reload(url: url)
        if failed { suspendHistory() }
        if store.bool(forKey: "AutoReload") { startWatching() }
    }

    // Assign outside init so loaded.didSet also disables persistence in History.
    private(set) var historySuspended = false
    private func suspendHistory() {
        historySuspended = true
        var fallback = Configuration()
        fallback.history = false
        fallback.saveHistory = false
        loaded = fallback
    }

    func reload(url: URL? = nil) {
        reload(url: url ?? file, automatic: false)
    }

    private func reload(url: URL, automatic: Bool) {
        if url == file { lastRead = Revision(url) }
        do {
            let configuration = try Configuration(file: url, onLuaError: onLuaError)
            historySuspended = false
            loaded = configuration
            failure = nil
            if automatic { onAutomaticReload?() }
        } catch CocoaError.fileReadNoSuchFile {
            guard !automatic else { return }
            historySuspended = false
            loaded = Configuration()
            failure = nil
        } catch ConfigError.lua(let message) {
            failure = message
        } catch {
            failure = "設定ファイルを確認してください。"
        }
    }
}
