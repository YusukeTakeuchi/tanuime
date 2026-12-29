import Foundation
import Darwin

struct DictionaryImport {
    enum Format: String { case auto, tsv, csv, skk }
    enum Failure: Error {
        case unreadable, encoding, empty, limit, malformed(Int)

        var message: String {
            switch self {
            case .unreadable: return "設定フォルダ内の辞書を開けません。"
            case .encoding: return "辞書の文字コードを確認してください。"
            case .empty: return "読み込める単語がありません。"
            case .limit: return "辞書のサイズまたは登録件数が上限を超えました。"
            case .malformed(let line): return "辞書の \(line) 行目の形式を確認してください。"
            }
        }
    }

    let directory: URL
    private var remainingBytes = 16 * 1024 * 1024
    private var remainingEntries = 500_000
    private var remainingFiles = 32

    init(directory: URL) { self.directory = directory }

    // Open relative to a directory descriptor. Refuse symlinks anywhere in
    // the relative path and avoid blocking the input thread on a FIFO.
    private mutating func read(_ path: String) throws -> Data {
        guard remainingFiles > 0 else { throw Failure.limit }
        remainingFiles -= 1
        guard !path.hasPrefix("/"), !path.utf8.contains(0), !path.split(separator: "/").contains("..")
        else { throw Failure.unreadable }
        let root = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard root >= 0 else { throw Failure.unreadable }
        defer { close(root) }
        let fd = openat(root, path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { throw Failure.unreadable }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw Failure.unreadable }
        guard info.st_size <= remainingBytes else { throw Failure.limit }
        let data: Data
        do { data = try file.read(upToCount: remainingBytes + 1) ?? Data() }
        catch { throw Failure.unreadable }
        guard data.count == info.st_size else { throw Failure.unreadable }
        guard data.count <= remainingBytes else { throw Failure.limit }
        remainingBytes -= data.count
        return data
    }

    private func decode(_ data: Data, encoding: String) throws -> String {
        let codec: String.Encoding
        switch encoding {
        case "auto":
            codec = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff]) ? .utf16 : .utf8
        case "utf-8": codec = .utf8
        case "shift_jis": codec = .shiftJIS
        case "euc-jp": codec = .japaneseEUC
        default: throw Failure.encoding
        }
        guard var text = String(data: data, encoding: codec), !text.utf8.contains(0) else { throw Failure.encoding }
        if text.first == "\u{feff}" { text.removeFirst() }
        return text
    }

    mutating func load(path: String, format: String, encoding: String,
                       into words: inout [String: [Choice]]) throws {
        guard var kind = Format(rawValue: format) else { throw ConfigError.invalid }
        let data = try read(path)
        let text = try decode(data, encoding: encoding)
        var inOkuri = false
        let initial = remainingEntries
        var number = 0
        var rest = text[...]
        while !rest.isEmpty {
            let line = rest.prefix { !$0.isNewline }
            rest = rest[line.endIndex...].dropFirst()
            number += 1
            guard line.utf8.count <= 65536 else { throw Failure.limit }
            if line.isEmpty || line.allSatisfy(\.isWhitespace) { continue }
            if line.hasPrefix(";;") {
                if line.hasPrefix(";; okuri-ari") { inOkuri = true }
                if line.hasPrefix(";; okuri-nasi") { inOkuri = false }
                continue
            }
            if line.first == "!" || line.first == "#" { continue }
            if kind == .auto {
                if let split = line.firstIndex(where: \.isWhitespace),
                   line[split...].drop(while: \.isWhitespace).first == "/", line.last == "/" {
                    kind = .skk
                } else if line.contains("\t") { kind = .tsv }
                else { kind = .csv }
            }
            let invalid = Failure.malformed(number)
            func register(_ key: String, _ value: String, _ note: String? = nil) throws {
                guard !key.isEmpty, !value.isEmpty, key.utf8.count <= 4096, value.utf8.count <= 4096
                else { throw invalid }
                guard remainingEntries > 0 else { throw Failure.limit }
                remainingEntries -= 1
                let choice = Choice(text: value, source: "user", annotation: note)
                words[key, default: []].append(choice)
            }
            if kind == .skk {
                if inOkuri { continue }
                guard let space = line.firstIndex(where: \.isWhitespace) else { throw invalid }
                let key = String(line[..<space])
                let list = line[space...].drop(while: \.isWhitespace)
                guard list.first == "/", list.last == "/" else { throw invalid }
                if let suffix = key.last, suffix.isASCII && suffix.isLetter && key.first?.isASCII == false { continue }
                for item in list.split(separator: "/") {
                    let fields = item.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
                    guard let value = fields.first, !value.isEmpty else { throw invalid }
                    if value.first == "(" || value.first == "[" { continue }
                    try register(key, String(value), fields.count > 1 ? String(fields[1]) : nil)
                }
            } else {
                let fields = kind == .tsv
                    ? line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                    : try Self.csv(line, invalid: invalid)
                guard fields.count >= 2 else { throw invalid }
                if remainingEntries == initial && ["reading", "よみ", "読み"].contains(fields[0]) &&
                    ["word", "text", "単語", "語句"].contains(fields[1]) { continue }
                try register(fields[0], fields[1])
            }
        }
        guard initial != remainingEntries else { throw Failure.empty }
    }

    // One record per line, allowing quoted commas and doubled quotes.
    private static func csv(_ line: Substring, invalid: Failure) throws -> [String] {
        var rest = line
        var fields = [String]()
        repeat {
            var value = ""
            if rest.first == "\"" {
                rest.removeFirst()
                while true {
                    guard let end = rest.firstIndex(of: "\"") else { throw invalid }
                    value += rest[..<end]
                    rest = rest[rest.index(after: end)...]
                    if rest.first != "\"" { break }
                    value.append("\"")
                    rest.removeFirst()
                }
            } else {
                let field = rest.prefix { $0 != "," }
                guard !field.contains("\"") else { throw invalid }
                value = String(field)
                rest = rest[field.endIndex...]
            }
            fields.append(value)
            if rest.isEmpty { return fields }
            guard rest.removeFirst() == "," else { throw invalid }
        } while true
    }
}
