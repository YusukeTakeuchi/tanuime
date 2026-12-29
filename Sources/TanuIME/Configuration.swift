import Foundation

enum Binding: Equatable {
    case action(Action), callback(Int), insert(String), commit(String)
}

struct Configuration {
    private var runtime: LuaRuntime?
    private var hasFilters = false
    private var hasProviders = false
    var pageSize = 9
    var history = true
    var symbols = [String: String]()
    var words = [String: [String]]()
    var bindings = [String: [String: Binding]]()

    init() {}

    init(script: String) throws {
        let lua = try LuaRuntime(script)
        runtime = lua
        for row in lua.rows {
            if row[0] == "provider" { hasProviders = true; continue }
            if row[0] == "filter" { hasFilters = true; continue }
            let key = row[1]
            switch row[0] {
            case "page_size": pageSize = Int(key)!
            case "history": history = key == "true"
            case "symbol":
                guard key.count == 1 else { throw ConfigError.invalid }
                symbols[key] = row[2]
            case "word": words[key, default: []].append(row[2])
            case "notify": Notice.show(key)
            case "map", "callback":
                guard ["*", "idle", "composing", "converting", "kana"].contains(key) else { throw ConfigError.invalid }
                let binding: Binding
                if row[0] == "callback", let id = Int(row[3]) {
                    binding = .callback(id)
                } else if let action = Action(rawValue: row[3]) {
                    binding = .action(action)
                } else { throw ConfigError.invalid }
                bindings[key, default: [:]][row[2].lowercased()] = binding
            default: throw ConfigError.invalid
            }
        }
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
    static let shared = Settings()
    nonisolated static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/tanuime/init.lua")
    private var loaded = Configuration()
    var disabled = false
    var current: Configuration { disabled ? Configuration() : loaded }
    private(set) var failed = false

    init(url: URL = Settings.url) { reload(url: url) }

    func reload(url: URL = Settings.url) {
        do {
            let script = try String(contentsOf: url, encoding: .utf8)
            loaded = try Configuration(script: script)
            failed = false
        } catch CocoaError.fileReadNoSuchFile {
            loaded = Configuration()
            failed = false
        } catch {
            failed = true
        }
    }
}
