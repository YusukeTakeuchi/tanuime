import Foundation

struct Configuration {
    var pageSize = 9
    var history = true
    var symbols = [String: String]()
    var words = [String: [String]]()
    var bindings = [String: [String: Action]]()

    init() {}

    init(script: String) throws {
        let lua = try LuaRuntime(script)
        for row in lua.rows {
            let key = row[1]
            switch row[0] {
            case "page_size": pageSize = Int(key)!
            case "history": history = key == "true"
            case "symbol":
                guard key.count == 1 else { throw ConfigError.invalid }
                symbols[key] = row[2]
            case "word": words[key, default: []].append(row[2])
            case "map":
                guard ["*", "idle", "composing", "converting", "kana"].contains(key),
                      let action = Action(rawValue: row[3]) else { throw ConfigError.invalid }
                bindings[key, default: [:]][row[2].lowercased()] = action
            default: throw ConfigError.invalid
            }
        }
    }

    func binding(_ state: String, _ key: String) -> Action? {
        bindings[state]?[key] ?? bindings["*"]?[key]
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
