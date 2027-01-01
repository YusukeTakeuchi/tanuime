import AppKit
import Testing
@testable import TanuIME

@Test func jisKeys() {
    #expect(JIS.mode(102) == JIS.roman)
    #expect(JIS.mode(104) == JIS.japanese)
    #expect(JIS.symbol(93, shifted: false, characters: "") == "¥")
    #expect(JIS.symbol(93, shifted: true, characters: "") == "|")
    #expect(JIS.symbol(94, shifted: false, characters: "") == "\\")
    #expect(JIS.symbol(94, shifted: true, characters: "") == "_")
    #expect(JIS.symbol(30, shifted: false, characters: "[") == "「")
    #expect(JIS.symbol(42, shifted: false, characters: "]") == "」")
    #expect(JIS.symbol(27, shifted: false, characters: "-") == "ー")
}

@Test func halfWidthKeys() {
    for c in "0123456789%#$&*()+:;=@^_" {
        #expect(JIS.symbol(0, shifted: !c.isNumber, characters: String(c)) == String(c))
    }
    for key in ["a", "A", " ", "\t", "\r", "\u{F700}", "12"] {
        #expect(JIS.symbol(0, shifted: false, characters: key) == nil)
    }
}

@MainActor @Test func mixedHalfWidthConversion() {
    let session = Session(history: History())
    for c in "yosan50%zou" {
        let key = String(c)
        if let symbol = JIS.symbol(0, shifted: c == "%", characters: key) {
            session.insert(symbol, literal: true)
        } else if let letter = JIS.letter(key, shifted: false) {
            session.insert(letter)
        }
    }
    #expect(session.display == "よさん50%ぞう")
    session.cycle()
    #expect(session.display.contains("50%"))
    session.cancel()
    #expect(session.display == "よさん50%ぞう")
}

@MainActor @Test func conversion() {
    let session = Session(history: History())
    for c in "nihongo" { session.insert(String(c)) }
    #expect(session.display == "にほんご")
    session.cycle()
    #expect(session.current?.candidates.contains("日本語") == true)
    session.move(-1, resize: true)
    #expect(session.current?.reading == "にほん")
    session.move(1)
    #expect(session.current?.reading == "ご")
    session.move(-1)
    session.move(1, resize: true)
    #expect(session.current?.reading == "にほんご")
    session.cancel()
    #expect(session.finish() == "にほんご")
    #expect(session.display.isEmpty)
}

@MainActor @Test func learn() {
    let history = History()
    let s = Session(history: history)
    s.insert("はし", literal: true)
    s.cycle()
    s.cycle()
    let chosen = s.finish()
    s.insert("はし", literal: true)
    s.cycle()
    #expect(s.display == chosen)
}

@MainActor @Test func selectedHiraganaOutranksUserWord() throws {
    let suite = "TanuIMETests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let config = try Configuration(script: "require('tanuime').word('ある', '∃')")
    let s = Session(history: History(store: defaults))
    s.config = config
    for c in "aru" { s.insert(String(c)) }
    #expect(s.preview() == "∃")
    #expect(s.finish() == "ある")
    for c in "aru" { s.insert(String(c)) }
    s.cycle()
    #expect(s.display == "∃")
    let index = try #require(s.current?.candidates.firstIndex(of: "ある"))
    for _ in 0..<index { s.cycle() }
    #expect(s.finish() == "ある")

    let restored = Session(history: History(store: defaults))
    restored.config = config
    for c in "aru" { restored.insert(String(c)) }
    #expect(restored.preview() == "ある")
    restored.cycle()
    #expect(restored.display == "ある")
    restored.cycle()
    #expect(restored.finish() == "∃")
    for c in "aru" { restored.insert(String(c)) }
    #expect(restored.preview() == "∃")
}

@MainActor @Test func onlyLatestExactChoiceOutranksUserWords() throws {
    let history = History()
    let s = Session(history: history)
    s.config = try Configuration(script: """
    local ime = require('tanuime')
    ime.word('きゃっぷ', '帽子')
    ime.candidates(function(ctx) return {'hat'} end)
    """)
    func convert() throws -> [String] {
        for c in "kyappu" { s.insert(String(c)) }
        s.cycle()
        return try #require(s.current?.candidates)
    }
    func commit(_ text: String, from list: [String]) throws {
        s.cycle(try #require(list.firstIndex(of: text)))
        #expect(s.finish() == text)
        #expect(history.choice("きゃっぷ") == text)
    }
    let initial = try convert()
    #expect(initial.prefix(2) == ["hat", "帽子"])
    try commit("キャップ", from: initial)
    let kana = try convert()
    #expect(kana.prefix(3) == ["hat", "キャップ", "帽子"])
    try commit("CAP", from: kana)
    let latin = try convert()
    #expect(latin.prefix(4) == ["hat", "CAP", "帽子", "キャップ"])
    try commit("GAP", from: latin)
    let corrected = try convert()
    #expect(corrected.prefix(4) == ["hat", "帽子", "CAP", "キャップ"])
    #expect(s.current?.choices.first { $0.source == "correction" }?.text == "GAP")
}

@MainActor @Test func editing() {
    let s = Session(history: History())
    for c in "konnnichiha" { s.insert(String(c)) }
    #expect(s.display == "こんにちは")
    s.delete()
    s.insert("わ", literal: true)
    #expect(s.finish() == "こんにちわ")
    s.insert("n")
    #expect(s.finish() == "ん")
}

@MainActor @Test func doubleNConsumesBothKeys() {
    let s = Session(history: History())
    for c in "hanni" { s.insert(String(c)) }
    #expect(s.display == "はんい")
    s.cycle()
    #expect(s.current?.candidates.contains("範囲") == true)
    s.cancel()
    #expect(s.finish() == "はんい")
    for (keys, expected) in [("hannni", "はんに"), ("rennai", "れんあい"),
                             ("sennyuu", "せんゆう"), ("honn", "ほん")] {
        for c in keys { s.insert(String(c)) }
        #expect(s.finish() == expected)
    }
}

@MainActor @Test func literalFinalN() {
    let s = Session(history: History())
    s.insert("Amazon", literal: true)
    #expect(s.reading == "Amazon")
    #expect(s.finish() == "Amazon")

    s.insert("Amazon", literal: true)
    s.insert("。", literal: true)
    #expect(s.display == "Amazon。")
    #expect(s.finish() == "Amazon。")
}

@MainActor @Test func nasalAtCursorUsesLocalInputStyle() {
    let s = Session(history: History())
    s.insert("Amazon", literal: true)
    s.insert("n")
    s.move(-1)
    s.insert("。", literal: true)
    #expect(s.finish() == "Amazon。ん")

    s.insert("Amazon", literal: true)
    s.move(-6)
    s.insert("n")
    s.insert("。", literal: true)
    #expect(s.finish() == "ん。Amazon")
}

@MainActor @Test func nasalBeforePunctuation() {
    let s = Session(history: History())
    for c in "hon" { s.insert(String(c)) }
    s.insert("。", literal: true)
    #expect(s.finish() == "ほん。")
    for c in "hannnou" { s.insert(String(c)) }
    #expect(s.finish() == "はんのう")
}

@MainActor @Test func candidatePages() throws {
    let session = Session(history: History())
    session.insert("にほんご", literal: true)
    session.cycle()
    let first = try #require(session.current)
    try #require(first.candidates.count > 9)
    #expect(first.page == 0..<9)
    #expect(session.selectRow(8))
    session.cycle()
    #expect(session.current?.page.lowerBound == 9)
    #expect(session.selectRow(0))
    #expect(session.display == first.candidates[9])
    session.cycle(-1)
    #expect(session.current?.page == 0..<9)
    #expect(session.selectRow(0))
    session.cycle(-1)
    let last = try #require(session.current)
    #expect(last.page.upperBound == first.candidates.count)
    #expect(!session.selectRow(last.page.count))
    session.cycle()
    #expect(session.current?.index == 0)
    session.cancel()
    #expect(!session.selectRow(0))
}

@MainActor @Test func popupPosition() {
    let screen = NSRect(x: -1440, y: 50, width: 1440, height: 850)
    let size = NSSize(width: 200, height: 275)
    let bottom = NSRect(x: -10, y: 55, width: 1, height: 20)
    let above = CandidatePanel.frame(size: size, anchor: bottom, screen: screen)
    #expect(screen.contains(above))
    #expect(above.minY > bottom.maxY)
    let top = NSRect(x: -800, y: 800, width: 1, height: 20)
    let below = CandidatePanel.frame(size: size, anchor: top, screen: screen)
    #expect(below.minX == top.minX)
    #expect(below.maxY < top.minY)
}

@Test func kanaShortcuts() {
    #expect(JIS.kanaShortcut(40, flags: .control) == .katakana)
    #expect(JIS.kanaShortcut(38, flags: .control) == .hiragana)
    #expect(JIS.kanaShortcut(40, flags: [.command, .control]) == nil)
    #expect(JIS.kanaShortcut(38, flags: []) == nil)
}

@MainActor @Test func switchKana() {
    let s = Session(history: History())
    s.convertKana(.katakana)
    #expect(s.current == nil)
    for c in "nihon" { s.insert(String(c)) }
    s.convertKana(.katakana)
    #expect(s.display == "ニホン")
    #expect(!s.selectRow(0))
    s.convertKana(.hiragana)
    #expect(s.display == "にほん")
    s.cycle()
    #expect(s.current?.candidates.contains("日本") == true)
    s.convertKana(.katakana)
    #expect(s.finish() == "ニホン")
}

@MainActor @Test func kanaInSelectedSegment() {
    let s = Session(history: History())
    s.insert("にほんご", literal: true)
    s.cycle()
    s.move(-1, resize: true)
    s.convertKana(.katakana)
    s.move(1)
    s.convertKana(.hiragana)
    #expect(s.display == "ニホンご")
    #expect(s.selection == NSRange(location: 3, length: 1))
    s.cancel()
    #expect(s.finish() == "にほんご")
}

@MainActor @Test func segmentHighlight() {
    let s = Session(history: History())
    s.insert("にほんご", literal: true)
    s.cycle()
    s.move(-1, resize: true)
    #expect(s.readingHeader.string == " にほん   ご")
    #expect(s.markedText.string == s.display)
    let boundary = s.selection.length
    #expect(s.markedText.attribute(.underlineStyle, at: 0, effectiveRange: nil) as? Int == NSUnderlineStyle.thick.rawValue)
    #expect(s.markedText.attribute(.markedClauseSegment, at: boundary, effectiveRange: nil) as? Int == 1)
    s.move(1)
    #expect(s.readingHeader.string == "にほん   ご ")
    #expect(s.markedText.attribute(.underlineStyle, at: 0, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
    #expect(s.markedText.attribute(.underlineStyle, at: boundary, effectiveRange: nil) as? Int == NSUnderlineStyle.thick.rawValue)
    s.move(-1)
    s.move(1, resize: true)
    #expect(s.readingHeader.string == " にほんご ")
    s.cancel()
    #expect(s.readingHeader.length == 0)
    #expect(s.markedText.string == "にほんご")
}

@MainActor @Test func exactReadingHiddenByCorrection() throws {
    let history = History()
    let session = Session(history: history)
    for c in "kaki" { session.insert(String(c)) }
    session.cycle()
    let choices = try #require(session.current?.choices)
    let index = try #require(choices.firstIndex { $0.text == "書き" })
    #expect(choices[index].source == "dictionary")
    session.cycle(index)
    #expect(session.finish() == "書き")

    session.insert("かき", literal: true)
    session.cycle()
    #expect(session.display == "書き")
    #expect(session.current?.candidates.filter { $0 == "書き" }.count == 1)
}

@MainActor @Test func exactReadingsBeforeCorrections() throws {
    let history = History()
    let session = Session(history: history)
    for c in "kyappu" { session.insert(String(c)) }
    session.cycle()
    let candidates = try #require(session.current?.candidates)
    #expect(candidates.first == "キャップ")
    let gap = try #require(candidates.firstIndex(of: "ギャップ"))
    let latinGap = try #require(candidates.firstIndex(of: "GAP"))
    for item in ["キャップ", "CAP", "きゃっぷ"] {
        let index = try #require(candidates.firstIndex(of: item))
        #expect(index < min(gap, latinGap))
    }
    #expect(Set(candidates).count == candidates.count)

    // Learning a correction should only promote it among other corrections.
    session.cycle(latinGap)
    #expect(session.finish() == "GAP")
    session.insert("きゃっぷ", literal: true)
    session.cycle()
    let learned = try #require(session.current?.candidates)
    #expect(learned.first == "キャップ")
    // Literal kana has no original romaji candidate, so compare dictionary ranks without it.
    #expect(!learned.contains("kyappu"))
    let before = candidates.filter { $0 != "kyappu" }
    #expect(learned.firstIndex(of: "GAP") == before.firstIndex { $0 == "GAP" || $0 == "ギャップ" })
    session.cancel()
    _ = session.finish()

    session.insert("ぎゃっぷ", literal: true)
    session.cycle()
    #expect(session.display == "ギャップ")
}

@MainActor @Test func matchReadingAcrossWords() throws {
    let values = DictionaryEngine.shared.lookup("はしをわたる").choices.map(\.text)
    let bridge = try #require(values.firstIndex(of: "橋を渡る"))
    let corrected = try #require(values.firstIndex(of: "恥を渡る"))
    #expect(bridge < corrected)
}

@MainActor @Test func historyPersistsByDefaultAndRespectsOptOut() throws {
    let suite = "TanuIMETests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    History(store: defaults).learn("はし", "箸")
    #expect(History(store: defaults).choice("はし") == "箸")

    let url = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer { try? FileManager.default.removeItem(at: url) }
    func write(_ value: String) throws {
        try "require('tanuime').setup{save_history=\(value)}".write(to: url, atomically: true, encoding: .utf8)
    }
    try write("false")
    let settings = Settings(url: url, store: defaults)
    let history = settings.history
    #expect(history.choice("はし") == nil)
    history.learn("はし", "橋")
    settings.reload(url: url)
    #expect(history.choice("はし") == "橋")
    #expect(History(store: defaults).choice("はし") == "箸")

    try write("1")
    settings.reload(url: url)
    #expect(settings.failed)
    settings.disabled = true
    #expect(!settings.current.saveHistory)
    #expect(history.choice("はし") == "橋")
    settings.disabled = false

    try write("true")
    settings.reload(url: url)
    #expect(history.choice("はし") == "箸")
    history.learn("かみ", "紙")
    #expect(History(store: defaults).choice("かみ") == "紙")

    try write("false")
    settings.reload(url: url)
    #expect(history.choice("かみ") == nil)
}

@MainActor @Test(arguments: [
    "!", "require('tanuime').import_dictionary('missing-\(UUID().uuidString)')", "while true do end"
])
func startupFailureProtectsHistoryUntilFirstSuccessfulLoad(script: String) throws {
    let suite = "TanuIMETests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: url)
    }
    let saved = (1...513).map { ["読み\($0)", "表記\($0)"] }
    defaults.set(saved, forKey: "Choices")
    try script.write(to: url, atomically: true, encoding: .utf8)
    let settings = Settings(url: url, store: defaults)
    #expect(settings.failed)
    #expect(settings.historySuspended)
    #expect(!settings.current.history)
    #expect(!settings.current.saveHistory)
    #expect(settings.history.choice("読み1") == nil)

    let session = Session(history: settings.history)
    session.config = settings.current
    for key in "nihongo" { session.insert(String(key)) }
    session.cycle()
    #expect(session.finish() == "日本語")
    #expect(settings.history.choice("にほんご") == nil)
    #expect(defaults.array(forKey: "Choices") as? [[String]] == saved)

    settings.reload()
    settings.disabled = true
    #expect(!settings.current.history)
    #expect(!settings.current.saveHistory)
    settings.disabled = false
    try "require('tanuime').setup{history_limit=1024}".write(to: url, atomically: true, encoding: .utf8)
    settings.reload()
    #expect(!settings.failed)
    #expect(settings.current.history)
    #expect(!settings.historySuspended)
    #expect(settings.history.choice("読み513") == "表記513")
    settings.history.learn("はし", "箸")
    #expect(defaults.array(forKey: "Choices") as? [[String]] == [["はし", "箸"]] + saved)
}

@MainActor @Test func historyLimitKeepsRecentReadingsAcrossReloads() throws {
    let suite = "TanuIMETests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: url)
    }
    let settings = Settings(url: url, store: defaults)
    #expect(settings.current.historyLimit == 512)
    func reload(_ options: String) throws {
        try "require('tanuime').setup{\(options)}".write(to: url, atomically: true, encoding: .utf8)
        settings.reload(url: url)
    }
    let history = settings.history
    history.learn("はし", "箸")
    history.learn("かみ", "紙")
    history.learn("あめ", "雨")
    history.learn("はし", "橋")
    try reload("history_limit=2")
    #expect(history.choice("かみ") == nil)
    #expect(history.choice("はし") == "橋")
    #expect(history.choice("あめ") == "雨")
    for invalid in ["0", "-1", "1.5", "'2'", "true"] {
        try reload("history_limit=\(invalid)")
        #expect(settings.failed)
        #expect(settings.current.historyLimit == 2)
    }
    history.learn("かき", "柿")
    #expect(defaults.array(forKey: "Choices") as? [[String]] == [["かき", "柿"], ["はし", "橋"], ["はし", "箸"]])
    try reload("save_history=false, history_limit=1")
    history.learn("あめ", "飴")
    history.learn("かみ", "神")
    #expect(history.choice("あめ") == nil)
    #expect(history.choice("かみ") == "神")
    try reload("history_limit=1")
    #expect(history.choice("かき") == "柿")
    #expect(history.choice("はし") == nil)
    try reload("history_limit=1024")
    history.learn("かみ", "紙")
    #expect(history.choice("かき") == "柿")
    #expect(settings.current.historyLimit == 1024)
}

@Test func shiftedLetters() {
    for c in "abcdefghijklmnopqrstuvwxyz" {
        let key = String(c)
        #expect(JIS.letter(key, shifted: true) == key.uppercased())
        #expect(JIS.letter(key.uppercased(), shifted: true) == key.uppercased())
        #expect(JIS.letter(key, shifted: false) == key)
    }
    for other in [" ", "!", "1", "あ", "AB", ""] {
        #expect(JIS.letter(other, shifted: true) == nil)
    }
}

@MainActor @Test func automaticClauses() throws {
    let session = Session(history: History())
    session.insert("はしをわたる", literal: true)
    session.apply(.nextCandidate)
    try #require(session.parts.map(\.reading) == ["はしを", "わたる"])
    #expect(session.display == "橋を渡る")
    #expect(session.active == 0)
    session.apply(.nextSegment)
    #expect(session.selection == NSRange(location: 2, length: 2))
    session.apply(.nextCandidate)
    let changed = session.display
    #expect(changed.hasPrefix("橋を") && changed != "橋を渡る")
    session.apply(.prevSegment)
    #expect(session.active == 0)
    #expect(session.finish() == changed)
}

@MainActor @Test func combinedParticleEntries() {
    let session = Session(history: History())
    session.insert("わたしはがっこうにいく", literal: true)
    session.cycle()
    #expect(session.parts.map(\.reading) == ["わたしは", "がっこうに", "いく"])
    #expect(session.display == "私は学校に行く")
    session.cancel()
    #expect(session.finish() == "わたしはがっこうにいく")
}

@Test func symbolAnnotations() {
    for c in "%+¥\\|_｡｢｣､･" { #expect(CompositionDisplay.symbolWidth(c) == "半角") }
    for c in "％＋￥＼｜＿。「」、・ー〜" { #expect(CompositionDisplay.symbolWidth(c) == "全角") }
    for c in "aあ字1１🙂" { #expect(CompositionDisplay.symbolWidth(c) == nil) }
    #expect(Choice(text: "%", source: "kana").displayAnnotation == "半角")
    let choice = Choice(text: "％", source: "lua", annotation: "割合")
    #expect(choice.displayAnnotation == "全角  割合")
    var demoted = choice
    demoted.placement = .demoted
    #expect(demoted.displayAnnotation == "↓  全角  割合")
    #expect(demoted.annotation == "割合")
    #expect(choice.annotation == "割合")
    #expect(Choice(text: "50%", source: "kana").displayAnnotation == "% 半角")
}

@MainActor @Test func fullWidthNumberCandidates() throws {
    for (digits, wide) in [("123", "１２３"), ("007", "００７"), ("0", "０"), ("1234567890", "１２３４５６７８９０")] {
        let session = Session(history: History())
        for c in digits { session.insert(String(c), literal: true) }
        #expect(session.display == digits)
        session.cycle()
        let segment = try #require(session.current)
        #expect(segment.candidates.prefix(2).elementsEqual([digits, wide]))
        #expect(segment.candidates.filter { $0 == wide }.count == 1)
        #expect(segment.choices.prefix(2).map(\.displayAnnotation) == ["半角", "全角"])
        session.cycle()
        #expect(session.finish() == wide)
    }
}

@MainActor @Test func previewKeepsReading() {
    let history = History()
    let session = Session(history: history)
    #expect(session.preview() == nil)
    for c in "nihongo" { session.insert(String(c)) }
    #expect(session.preview() == "日本語")
    #expect(session.state == "composing")
    #expect(session.markedText.string == "にほんご")
    #expect(session.parts.isEmpty)
    #expect(session.finish() == "にほんご")
    #expect(history.choice("にほんご") == nil)
    #expect(session.preview() == nil)
}

@MainActor @Test func previewTracksEditsAndConversion() {
    let session = Session(history: History())
    session.config.words["はし"] = [Choice(text: "箸", source: "user")]
    session.insert("はしを", literal: true)
    session.delete()
    #expect(session.preview() == "箸")
    session.insert("をわたる", literal: true)
    let preview = session.preview()
    session.cycle()
    #expect(session.parts.count > 1)
    #expect(session.display == preview)
    #expect(session.preview() == nil)
    session.cancel()
    #expect(session.preview() == preview)
    session.convertKana(.katakana)
    #expect(session.preview() == nil)
}

@MainActor @Test func previewPosition() {
    let screen = NSRect(x: 0, y: 0, width: 800, height: 600)
    let size = NSSize(width: 110, height: 30)
    for y in [300, 575] {
        let anchor = NSRect(x: 780, y: y, width: 1, height: 20)
        let frame = CandidatePanel.frame(size: size, anchor: anchor, screen: screen, preferAbove: true)
        #expect(screen.contains(frame))
        #expect(y == 300 ? frame.minY > anchor.maxY : frame.maxY < anchor.minY)
    }
}

@MainActor @Test func previewFitsLastCharacter() {
    let label = NSTextField(labelWithString: "")
    for text in ["日", "日本", "日本語", "変換候補"] {
        let size = CandidatePanel.configurePreview(label, text: text)
        label.frame = NSRect(x: 10, y: 5, width: size.width - 20, height: 20)
        let available = label.frame.width
        label.sizeToFit()
        #expect(available >= label.frame.width)
    }
}

@MainActor @Test func originalRomaji() throws {
    let history = History()
    let s = Session(history: history)
    for spelling in ["si", "shi", "nihon", "app", "watashihagakkouniiku"] {
        for c in spelling { s.insert(String(c)) }
        let key = s.reading
        s.cycle()
        let original = s.display
        let count = s.parts.count
        if spelling == "watashihagakkouniiku" { #expect(count > 1) }
        let first = try #require(s.current)
        let index = try #require(first.candidates.firstIndex(of: spelling))
        #expect(first.page.contains(index))
        #expect(first.candidates.filter { $0 == spelling }.count == 1)
        s.cycle(index)
        #expect(s.markedText.string == spelling)
        s.cycle(-index)
        #expect(s.display == original)
        #expect(s.parts.count == count)
        #expect(s.selectRow(index))
        #expect(s.finish() == spelling)
        #expect(history.choice(key) == nil)
    }
}

@MainActor @Test(arguments: ["止め", "留め"]) func resizedCompoundHistory(suffix: String) throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let session = Session(history: History(store: defaults))
    for c in "pindome" { session.insert(String(c)) }
    let initial = session.preview()
    #expect(initial != "ピン" + suffix)
    #expect(session.finish() == "ぴんどめ")
    for c in "pindome" { session.insert(String(c)) }
    session.cycle()
    session.move(-1, resize: true)
    session.move(-1, resize: true)
    #expect(session.parts.map(\.reading) == ["ぴん", "どめ"])
    session.move(1)
    let index = try #require(session.current?.candidates.firstIndex(of: suffix))
    session.cycle(index)
    #expect(session.finish() == "ピン" + suffix)
    let history = History(store: defaults)
    #expect(history.choice("ぴんどめ") == "ピン" + suffix)
    #expect(history.choice("どめ") == suffix)
    let next = Session(history: history)
    next.insert("ぴんどめ", literal: true)
    #expect(next.preview() == "ピン" + suffix)
    next.cycle()
    #expect(next.finish() == "ピン" + suffix)
    #expect(history.choices("ぴんどめ").first?.compound == true)
    next.config.history = false
    next.insert("ぴんどめ", literal: true)
    #expect(next.preview() == initial)
    let snapshot = history.snapshot()
    let whole = try #require(snapshot.rows.first { $0.compound })
    #expect(history.delete(.entry(whole.id), from: snapshot))
    let restored = History(store: defaults)
    #expect(restored.choice("ぴんどめ") == nil)
    #expect(restored.choice("ぴん") == "ピン")
    #expect(restored.choice("どめ") == suffix)
}

@MainActor @Test func learnedSegmentBeforeAutomaticSplit() throws {
    let history = History()
    let session = Session(history: history)
    for c in "sotodetashunnkannowattawa" { session.insert(String(c)) }
    session.cycle()
    session.move(1, resize: true)
    session.move(1)
    for _ in "おわったわ" { session.move(1, resize: true) }
    #expect(session.parts.map(\.reading) == ["そとでた", "しゅんかんおわったわ"])
    session.move(-1)
    let index = try #require(session.current?.candidates.firstIndex(of: "外出た"))
    session.cycle(index)
    #expect(session.finish() == "外出た瞬間終わったわ")
    #expect(history.choice("そとでた") == "外出た")

    for c in "sotodeta" { session.insert(String(c)) }
    #expect(session.preview() == "外出た")
    #expect(session.finish() == "そとでた")
    for c in "sotodeta" { session.insert(String(c)) }
    session.cycle()
    #expect(session.parts.map(\.reading) == ["そとでた"])
    #expect(session.finish() == "外出た")
}

@Test func historyEvictsLeastRecentlyCommittedValues() throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set([["こう", "校"], ["こう", "甲", "compound"]], forKey: "Choices")
    let history = History(store: defaults)
    history.configure(save: true, limit: 2)
    history.learn("はし", "橋")
    for text in ["工", "公", "高", "甲", "港"] { history.learn("こう", text) }
    let restored = History(store: defaults)
    restored.configure(save: true, limit: 2)
    #expect(restored.choices("こう").map(\.text) == ["港", "甲", "高", "公", "工"])
    #expect(restored.choices("こう").map(\.compound) == [false, true, false, false, false])
    #expect(restored.choice("はし") == "橋")
    restored.learn("かみ", "紙")
    #expect(restored.choice("はし") == nil)
    #expect(restored.choices("こう").count == 5)
}

@MainActor @Test func recentCandidatesFollowCommits() throws {
    let history = History()
    let session = Session(history: history)
    for text in ["橋", "箸", "橋"] {
        session.insert("はし", literal: true)
        session.cycle()
        let index = try #require(session.current?.candidates.firstIndex(of: text))
        session.cycle(index)
        #expect(session.finish() == text)
    }
    session.insert("はし", literal: true)
    #expect(session.preview() == "橋")
    session.cycle()
    #expect(session.current?.candidates.prefix(2).elementsEqual(["橋", "箸"]) == true)
    session.cycle()
    session.cancel()
    #expect(history.choices("はし").map(\.text) == ["橋", "箸"])
    #expect(session.preview() == "橋")
}

@MainActor @Test func compoundAlternativesRemainSelectable() throws {
    let history = History()
    history.learn("ぴんどめ", "ピン留め", compound: true)
    history.learn("ぴんどめ", "ピン止め", compound: true)
    let session = Session(history: history)
    session.insert("ぴんどめ", literal: true)
    session.cycle()
    let part = try #require(session.current)
    #expect(Array(part.candidates.prefix(2)) == ["ピン止め", "ピン留め"])
    session.cycle()
    #expect(session.finish() == "ピン留め")
    session.insert("ぴんどめ", literal: true)
    session.cycle()
    #expect(session.current?.candidates.prefix(2).elementsEqual(["ピン留め", "ピン止め"]) == true)
}
