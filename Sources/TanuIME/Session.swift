import Foundation
import KanaKanjiConverterModuleWithDefaultDictionary

@MainActor
final class DictionaryEngine {
    static let shared = DictionaryEngine()
    private let converter: KanaKanjiConverter = {
        if let url = Bundle.main.url(forResource: "Dictionary", withExtension: nil) {
            return KanaKanjiConverter(dicdataStore: DicdataStore(dictionaryURL: url))
        }
        return .withDefaultDictionary()
    }()
    private let options = ConvertRequestOptions(
        N_best: 10, needTypoCorrection: true, requireJapanesePrediction: false,
        requireEnglishPrediction: false, keyboardLanguage: .ja_JP, learningType: .nothing,
        memoryDirectoryURL: FileManager.default.temporaryDirectory,
        sharedContainerURL: FileManager.default.temporaryDirectory,
        textReplacer: .empty, specialCandidateProviders: [],
        metadata: nil)

    func lookup(_ reading: String, preferred: String?) -> [String] {
        var text = ComposingText()
        text.insertAtCursorPosition(reading, inputStyle: .direct)
        defer { converter.stopComposition() }
        // Dictionary rubies are in katakana, including those for kanji and Latin outputs.
        let katakana = reading.applyingTransform(.hiraganaToKatakana, reverse: false) ?? reading
        var exact = [String]()
        var corrected = [String]()
        for candidate in converter.requestCandidates(text, options: options).mainResults {
            // A prefix candidate would silently discard the rest of the active segment.
            var remainder = text
            remainder.prefixComplete(composingCount: candidate.composingCount)
            guard remainder.isEmpty else { continue }
            if candidate.data.map(\.ruby).joined() == katakana {
                exact.append(candidate.text)
            } else {
                corrected.append(candidate.text)
            }
        }
        exact += [reading, katakana]
        // History may promote a choice within its group, never above a matching reading.
        if let preferred {
            if exact.contains(preferred) {
                exact.insert(preferred, at: 0)
            } else {
                corrected.insert(preferred, at: 0)
            }
        }
        var seen = Set<String>()
        return (exact + corrected).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

final class History {
    static let shared = History(store: .standard)
    private let store: UserDefaults?
    private var entries: [[String]]
    init(store: UserDefaults? = nil) {
        store?.register(defaults: ["SaveHistory": true])
        self.store = store?.bool(forKey: "SaveHistory") == true ? store : nil
        entries = (self.store?.array(forKey: "Choices") as? [[String]] ?? []).filter { $0.count == 2 }
    }
    func choice(_ key: String) -> String? { entries.first { $0[0] == key }?.last }
    func learn(_ key: String, _ value: String) {
        guard key.count <= 32, key != value else { return }
        entries.removeAll { $0[0] == key }
        entries.insert([key, value], at: 0)
        if entries.count > 512 { entries.removeLast() }
        store?.set(entries, forKey: "Choices")
    }
}

@MainActor
final class Session {
    enum Kana { case hiragana, katakana }

    struct Segment {
        let reading: String
        let candidates: [String]
        let pageSize: Int
        var page: Range<Int> {
            let start = index - index % pageSize
            return start..<min(start + pageSize, candidates.count)
        }
        var index = 0
        var directKana: String?
        var value: String { directKana ?? candidates[index] }
    }
    var config = Configuration()
    var state: String {
        if let current { return current.directKana == nil ? "converting" : "kana" }
        return display.isEmpty ? "idle" : "composing"
    }
    private var input = ComposingText()
    private let history: History
    private(set) var parts: [Segment] = []
    private(set) var active = 0
    init(history: History = .shared) { self.history = history }
    var current: Segment? { parts.isEmpty ? nil : parts[active] }
    var reading: String {
        let text = input.convertTarget
        return text.hasSuffix("n") ? String(text.dropLast()) + "ん" : text
    }
    var display: String { parts.isEmpty ? input.convertTarget : parts.map(\.value).joined() }
    var selection: NSRange {
        if let current {
            return NSRange(location: parts.prefix(active).map(\.value).joined().utf16.count,
                           length: current.value.utf16.count)
        }
        return NSRange(location: String(input.convertTargetBeforeCursor).utf16.count, length: 0)
    }
    func insert(_ text: String, literal: Bool = false) {
        // Let the romanization table consume both n's in ん (nni → んい, nnni → んに).
        if literal && input.convertTargetBeforeCursor.last == "n" {
            input.deleteBackwardFromCursorPosition(count: 1)
            input.insertAtCursorPosition("ん", inputStyle: .direct)
        }
        input.insertAtCursorPosition(text, inputStyle: literal ? .direct : .roman2kana)
    }
    func cancel() {
        if parts.isEmpty { input.stopComposition() }
        parts = []
        active = 0
    }
    func delete() {
        if parts.isEmpty { input.deleteBackwardFromCursorPosition(count: 1) }
        else { cancel() }
    }
    private func segment(_ key: String) -> Segment {
        let preferred = config.history ? history.choice(key) : nil
        var words = config.words[key] ?? []
        if let preferred, words.contains(preferred) { words.insert(preferred, at: 0) }
        let matches = DictionaryEngine.shared.lookup(key, preferred: preferred)
        var seen = Set<String>()
        return Segment(reading: key, candidates: (words + matches).filter { seen.insert($0).inserted },
                       pageSize: config.pageSize)
    }
    func convertKana(_ kana: Kana) {
        guard !display.isEmpty else { return }
        // Defer dictionary lookup until Space. Always convert from the original reading.
        let key = current?.reading ?? reading
        let value = key.applyingTransform(.hiraganaToKatakana, reverse: kana == .hiragana) ?? key
        if parts.isEmpty {
            parts = [Segment(reading: key, candidates: [], pageSize: config.pageSize, directKana: value)]
        } else {
            parts[active].directKana = value
        }
    }
    func selectRow(_ offset: Int) -> Bool {
        guard let current, current.directKana == nil, case let page = current.page, (0..<page.count).contains(offset) else { return false }
        parts[active].index = page.lowerBound + offset
        return true
    }
    func cycle(_ delta: Int = 1) {
        guard !display.isEmpty else { return }
        guard let current else {
            parts = [segment(reading)]
            return
        }
        if current.directKana != nil {
            parts[active] = segment(current.reading)
            return
        }
        let n = current.candidates.count
        parts[active].index = (current.index + n + delta) % n
    }
    func move(_ delta: Int, resize: Bool = false) {
        guard let current else {
            _ = input.moveCursorFromCursorPosition(count: delta)
            return
        }
        if !resize {
            active = (active + parts.count + delta) % parts.count
            return
        }
        // Rebuild only the two segments touching the boundary.
        let end = min(parts.count, active + 2)
        let joined = parts[active..<end].map(\.reading).joined()
        let size = current.reading.count + delta
        guard (1...joined.count).contains(size) else { return }
        var replacement = [segment(String(joined.prefix(size)))]
        if size < joined.count { replacement.append(segment(String(joined.dropFirst(size)))) }
        parts.replaceSubrange(active..<end, with: replacement)
    }
    func finish() -> String {
        let result = parts.isEmpty ? reading : display
        for part in parts where config.history && part.directKana == nil { history.learn(part.reading, part.value) }
        input.stopComposition()
        parts = []
        active = 0
        return result
    }
}
