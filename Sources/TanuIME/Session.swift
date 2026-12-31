import AppKit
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

    private var activeEntries = [DicdataElement]()

    func lookup(_ reading: String, entries: [DicdataElement] = [], preferred: [History.Entry] = [], contextual: String? = nil) -> (choices: [Choice], best: Candidate?) {
        // Sessions sharing the converter can still be composing with different settings.
        if entries != activeEntries {
            converter.importDynamicUserDictionary(entries)
            activeEntries = entries
        }
        var text = ComposingText()
        text.insertAtCursorPosition(reading, inputStyle: .direct)
        func fullMatches(typoCorrection: Bool) -> [Candidate] {
            var request = options
            request.needTypoCorrection = typoCorrection
            defer { converter.stopComposition() }
            return converter.requestCandidates(text, options: request).mainResults.filter { candidate in
                // A prefix candidate would silently discard the rest of the active segment.
                var remainder = text
                remainder.prefixComplete(composingCount: candidate.composingCount)
                return remainder.isEmpty
            }
        }

        let katakana = reading.applyingTransform(.hiraganaToKatakana, reverse: false) ?? reading
        var best: Candidate?
        var exact = [Choice]()
        var corrected = [Choice]()
        // azooKey deduplicates by surface form. A correction (ガキ → 書き)
        // can hide the exact entry (カキ → 書き), so rank exact matches separately.
        let mixed = fullMatches(typoCorrection: true)
        func matchesReading(_ candidate: Candidate) -> Bool {
            candidate.data.map(\.ruby).joined() == katakana
        }
        let ranked = mixed.allSatisfy { matchesReading($0) } ? mixed : fullMatches(typoCorrection: false) + mixed
        var seen = Set<String>()
        for candidate in ranked where matchesReading(candidate) && seen.insert(candidate.text).inserted {
            if best == nil { best = candidate }
            exact.append(Choice(text: candidate.text, source: "dictionary"))
        }
        for candidate in mixed where !seen.contains(candidate.text) {
            corrected.append(Choice(text: candidate.text, source: "correction"))
        }
        if let contextual {
            exact.removeAll { $0.text == contextual }
            exact.insert(Choice(text: contextual, source: "dictionary"), at: 0)
        }
        exact += [reading, katakana].map { Choice(text: $0, source: "kana") }
        if !reading.isEmpty, reading.allSatisfy({ $0.isASCII && $0.isNumber }),
           let wide = reading.applyingTransform(.fullwidthToHalfwidth, reverse: true) {
            let choice = exact.first { $0.text == wide } ?? Choice(text: wide, source: "kana")
            exact.removeAll { $0.text == wide }
            exact.insert(choice, at: 1)
        }
        // Never promote a correction above a matching reading.
        for entry in preferred.reversed() {
            if let i = exact.firstIndex(where: { $0.text == entry.text }) {
                exact.insert(exact.remove(at: i), at: 0)
            } else if entry.compound {
                exact.insert(Choice(text: entry.text, source: "dictionary"), at: 0)
            } else {
                corrected.removeAll { $0.text == entry.text }
                corrected.insert(Choice(text: entry.text, source: "correction"), at: 0)
            }
        }
        return ((exact + corrected).filter { !$0.text.isEmpty }, best)
    }

    // Some dictionary entries span a boundary, e.g. 私 + は学校 + に行く.
    // azooKey uses connection IDs 147...368 for particles.
    private func leadingParticle(in item: DicdataElement) -> String? {
        let particles = 147...368
        guard particles.contains(item.lcid), !particles.contains(item.rcid) else { return nil }
        let prefixes = ["から", "まで", "より", "は", "が", "を", "に", "で", "へ", "と", "の", "も"]
        return prefixes.first { prefix in
            item.word.hasPrefix(prefix) && item.word.count > prefix.count &&
                item.ruby.hasPrefix(prefix.applyingTransform(.hiraganaToKatakana, reverse: false) ?? prefix)
        }
    }

    // Use clause boundaries from the full sentence, preserving the original kana.
    func clauses(_ candidate: Candidate, reading: String) -> [(reading: String, text: String)] {
        var data = candidate.data[...]
        var rest = reading[...]
        var result: [(reading: String, text: String)] = []
        while !data.isEmpty {
            let clause = Candidate.makePrefixClauseCandidate(data: data)
            guard !clause.data.isEmpty else { return [] }
            var text = ""
            var length = 0
            for item in clause.data {
                if length > 0, let particle = leadingParticle(in: item) {
                    let boundary = length + particle.count
                    guard boundary < rest.count else { return [] }
                    result.append((String(rest.prefix(boundary)), text + particle))
                    rest = rest.dropFirst(boundary)
                    text = String(item.word.dropFirst(particle.count))
                    length = item.ruby.count - particle.count
                } else {
                    text += item.word
                    length += item.ruby.count
                }
            }
            guard length > 0, length <= rest.count, !text.isEmpty else { return [] }
            result.append((String(rest.prefix(length)), text))
            rest = rest.dropFirst(length)
            data = data.dropFirst(clause.data.count)
        }
        guard rest.isEmpty, result.map(\.text).joined() == candidate.text else { return [] }
        return result
    }
}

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
    private var limit = History.defaultLimit
    private lazy var entries = load()

    init(store: UserDefaults? = nil) { self.store = store }

    func configure(save: Bool, limit: Int) {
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
        let saved = store?.array(forKey: "Choices") as? [[String]] ?? []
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
    }
}

struct Choice {
    let text: String
    let source: String
    var learn = true
    var annotation: String?
    enum Placement { case normal, pinned, demoted }
    var placement = Placement.normal
}

@MainActor
final class Session {
    enum Kana { case hiragana, katakana }

    struct Segment {
        let reading: String
        let choices: [Choice]
        var candidates: [String] { choices.map(\.text) }
        let pageSize: Int
        var page: Range<Int> {
            let start = index - index % pageSize
            return start..<min(start + pageSize, choices.count)
        }
        var index = 0
        var directKana: String?
        var value: String { directKana ?? choices[index].text }
    }
    var config = Configuration()
    var beforeText: (() -> String?)?
    var applicationID: () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    var state: String {
        if let current { return current.directKana == nil ? "converting" : "kana" }
        return display.isEmpty ? "idle" : "composing"
    }
    private var romanTable: RomanTable?
    private var input = ComposingText()
    private let history: History
    private var resized = false
    private var clauses: [Segment] = []
    // The first clause offers the original spelling of the entire composition.
    // Keep the other clauses intact so cycling back restores their selections.
    var parts: [Segment] {
        guard clauses.count > 1, let first = clauses.first, first.directKana == nil,
              first.choices[first.index].source == "romaji" else { return clauses }
        return [Segment(reading: reading, choices: first.choices, pageSize: first.pageSize, index: first.index)]
    }

    private var romaji: String? {
        var spelling = ""
        for element in input.input {
            guard element.inputStyle != .direct, case let .character(c) = element.piece,
                  c.isASCII, c.isLetter else { return nil }
            spelling.append(c)
        }
        return spelling.isEmpty ? nil : spelling
    }
    private(set) var active = 0
    init(history: History) { self.history = history }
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
        // Retain the same table across reloads until this composition ends.
        if input.isEmpty { romanTable = config.romanTable }
        // Let the romanization table consume both n's in ん (nni → んい, nnni → んに).
        if literal && input.convertTargetBeforeCursor.last == "n" {
            input.deleteBackwardFromCursorPosition(count: 1)
            input.insertAtCursorPosition("ん", inputStyle: .direct)
        }
        input.insertAtCursorPosition(text, inputStyle: literal ? .direct : (romanTable?.style ?? .roman2kana))
    }
    func cancel() {
        if parts.isEmpty { discard(); return }
        clauses = []
        resized = false
        active = 0
    }
    func delete() {
        if parts.isEmpty { input.deleteBackwardFromCursorPosition(count: 1) }
        else { cancel() }
    }
    func discard() {
        input.stopComposition()
        romanTable = nil
        clauses = []
        resized = false
        active = 0
    }

    func context(reading key: String? = nil) -> [String: Any] {
        var ctx: [String: Any] = [
            "state": state, "reading": key ?? current?.reading ?? reading,
            "full_reading": reading, "text": display,
            "segments": parts.map { ["reading": $0.reading, "text": $0.value] },
            "segment_count": parts.count, "candidate_count": current?.choices.count ?? 0
        ]
        ctx["before_text"] = beforeText?()
        ctx["app"] = applicationID()
        if let current {
            ctx["segment_index"] = active + 1
            if current.directKana == nil { ctx["candidate_index"] = current.index + 1 }
        }
        return ctx
    }

    private func segments(_ key: String, split: Bool = false, spelling: String? = nil, contextual: String? = nil) -> [Segment] {
        let learned = config.history ? history.choices(key) : []
        var words = config.words[key] ?? []
        var dynamic = config.dynamic(context(reading: key))
        for entry in learned.reversed() {
            if let i = dynamic.firstIndex(where: { $0.learn && $0.text == entry.text }) {
                dynamic.insert(dynamic.remove(at: i), at: 0)
            }
            if let i = words.firstIndex(where: { $0.text == entry.text }) {
                words.insert(words.remove(at: i), at: 0)
            }
        }
        let custom = dynamic + words
        let preferred = learned.filter { entry in !custom.contains { $0.text == entry.text } }
        let engine = DictionaryEngine.shared
        let (matches, best) = engine.lookup(key, entries: config.dictionaryEntries, preferred: preferred, contextual: contextual)
        // Splitting the dictionary's best result would discard the learned selection.
        // Corrections stay below exact matches and must not suppress splitting.
        let learnedMatch = preferred.contains { $0.text == matches.first?.text }
        let pins = config.pins[key] ?? []
        if split, !learnedMatch, custom.isEmpty, pins.isEmpty, let best {
            let clauses = engine.clauses(best, reading: key)
            if clauses.count > 1 {
                return clauses.enumerated().flatMap { index, clause in
                    segments(clause.reading, spelling: index == 0 ? spelling : nil, contextual: clause.text)
                }
            }
        }
        var candidates = custom + matches
        // Only the newest entry may cross the user dictionary boundary.
        var priorityCount = custom.count
        if !words.isEmpty, learnedMatch, matches.first?.text == learned.first?.text {
            candidates.insert(candidates.remove(at: custom.count), at: dynamic.count)
            priorityCount += 1
        }
        if let spelling {
            let position = min(candidates.count, max(priorityCount, min(4, config.pageSize - 1), 1))
            candidates.insert(Choice(text: spelling, source: "romaji", learn: false), at: position)
        }
        let filtered = config.filter(candidates, preferred: learned.first?.text, context: context(reading: key))
        var seen = Set<String>()
        var choices = filtered.filter { seen.insert($0.text).inserted }
        if let demoted = config.demotions[key] {
            var tail = [Choice]()
            choices.removeAll { choice in
                guard demoted.contains(choice.text) else { return false }
                var marked = choice
                marked.placement = .demoted
                tail.append(marked)
                return true
            }
            choices += tail
        }
        if !pins.isEmpty {
            // Reserve all pinned texts before placing any of them, including sparse ranks.
            let texts = Set(pins.map(\.text))
            var existing = [String: Choice]()
            for choice in choices + candidates where texts.contains(choice.text) && existing[choice.text] == nil {
                existing[choice.text] = choice
            }
            choices.removeAll { texts.contains($0.text) }
            for pin in pins {
                var choice = existing[pin.text] ?? Choice(text: pin.text, source: "user")
                choice.placement = .pinned
                choices.insert(choice, at: min(pin.rank - 1, choices.count))
            }
        }
        if choices.isEmpty { choices = [Choice(text: key, source: "kana")] }
        return [Segment(reading: key, choices: choices, pageSize: config.pageSize)]
    }
    func convertKana(_ kana: Kana) {
        guard !display.isEmpty else { return }
        // Defer dictionary lookup until Space. Always convert from the original reading.
        if parts.count != clauses.count { clauses = [] }
        let key = current?.reading ?? reading
        let value = key.applyingTransform(.hiraganaToKatakana, reverse: kana == .hiragana) ?? key
        if parts.isEmpty {
            clauses = [Segment(reading: key, choices: [], pageSize: config.pageSize, directKana: value)]
        } else {
            clauses[active].directKana = value
        }
    }
    func selectRow(_ offset: Int) -> Bool {
        guard let current, current.directKana == nil, case let page = current.page, (0..<page.count).contains(offset) else { return false }
        clauses[active].index = page.lowerBound + offset
        return true
    }
    var canPreview: Bool { config.preview && state == "composing" }

    // Keep preview candidates out of parts so finish() commits only the reading.
    func preview() -> String? {
        guard canPreview else { return nil }
        return segments(reading, split: true, spelling: romaji).map(\.value).joined()
    }

    func cycle(_ delta: Int = 1) {
        guard !display.isEmpty else { return }
        guard let current else {
            clauses = segments(reading, split: true, spelling: romaji)
            return
        }
        if current.directKana != nil {
            clauses.replaceSubrange(active...active, with: segments(current.reading, split: current.choices.isEmpty, spelling: active == 0 ? romaji : nil))
            return
        }
        let n = current.choices.count
        clauses[active].index = (current.index + n + delta) % n
    }
    func move(_ delta: Int, resize: Bool = false) {
        guard let current else {
            _ = input.moveCursorFromCursorPosition(count: delta)
            return
        }
        if parts.count != clauses.count { return }
        if !resize {
            active = (active + parts.count + delta) % parts.count
            return
        }
        // Rebuild only the two segments touching the boundary.
        let end = min(parts.count, active + 2)
        let joined = parts[active..<end].map(\.reading).joined()
        let size = current.reading.count + delta
        guard (1...joined.count).contains(size) else { return }
        var replacement = segments(String(joined.prefix(size)), spelling: active == 0 ? romaji : nil)
        if size < joined.count { replacement += segments(String(joined.dropFirst(size))) }
        resized = true
        clauses.replaceSubrange(active..<end, with: replacement)
    }
    func finish() -> String {
        let result = parts.isEmpty ? reading : display
        if config.history {
            let learnable = parts.filter { $0.directKana == nil && $0.choices[$0.index].learn }
            for part in learnable { history.learn(part.reading, part.value) }
            // Preserve deliberate boundary edits without memorizing automatic sentence splits.
            if resized, parts.count > 1, learnable.count == parts.count {
                history.learn(reading, result, compound: true)
            }
        }
        discard()
        return result
    }
}
