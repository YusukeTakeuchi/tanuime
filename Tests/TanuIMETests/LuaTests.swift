import AppKit
import Testing
@testable import TanuIME

@MainActor @Test func staticSettings() throws {
    let history = History()
    let s = Session(history: history)
    s.config = try Configuration(script: """
    local ime = require("tanuime")
    ime.setup{history=false, page_size=2}
    ime.map("*", "<C-f>", "cursor_right")
    ime.unmap("idle", "<C-f>")
    ime.symbol(",", "，")
    for _,word in ipairs({"Tanu", "狸", "狸"}) do ime.word("たぬ", word) end
    """)
    #expect(s.config.symbols[","] == "，")
    #expect(s.config.binding(s.state, "<c-f>") == .action(.pass))
    s.insert("たぬ", literal: true)
    #expect(s.config.binding(s.state, "<c-f>") == .action(.cursorRight))
    s.apply(.convert)
    #expect(s.current?.page == 0..<2)
    #expect(s.display == "Tanu")
    #expect(s.selectRow(1))
    #expect(s.finish() == "狸")
    #expect(history.choice("たぬ") == nil)
}

@MainActor @Test func previewSetting() throws {
    let session = Session(history: History())
    session.insert("たぬ", literal: true)
    #expect(session.canPreview)
    session.config = try Configuration(script: """
    local ime = require("tanuime")
    ime.setup{preview=false}
    local calls = 0
    ime.candidates(function()
      calls = calls + 1
      return {"候補" .. calls}
    end)
    """)
    #expect(!session.canPreview)
    #expect(session.preview() == nil)
    session.cycle()
    #expect(session.display == "候補1")
    session.cancel()
    session.config = try Configuration(script: "require('tanuime').setup{preview=true}")
    #expect(session.preview() != nil)
}

@MainActor @Test func reloadAndLimits() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let settings = Settings(url: url)
    #expect(!settings.failed)
    try "require('tanuime').setup{page_size=4}".write(to: url, atomically: true, encoding: .utf8)
    settings.reload(url: url)
    #expect(settings.current.pageSize == 4)
    for invalid in ["!", "while true do end", "require('tanuime').setup{preview=1}",
                    "string.rep('a', 10000000)", "require('tanuime').setup{page_size=0}"] {
        try invalid.write(to: url, atomically: true, encoding: .utf8)
        settings.reload(url: url)
        #expect(settings.failed)
        #expect(settings.current.pageSize == 4)
    }
    settings.disabled = true
    #expect(settings.current.pageSize == 9)
}

@MainActor @Test func callbacks() throws {
    let history = History()
    let s = Session(history: history)
    s.config = try Configuration(script: """
    local ime = require('tanuime')
    ime.map('*','a', function(c) if c.state == 'idle' then return ime.commit('例') end end)
    ime.map('*','b', function(c) return ime.insert(c.text .. '！') end)
    ime.map('*','c', function(c) if c.segments[1].text == '時刻' and c.candidate_index == 1
      and c.segment_index == 1 then return 'commit' end end)
    ime.map('*','d', function() while true do end end)
    ime.map('*','e', function() error('failed') end)
    ime.candidates(function(c)
      if c.reading == 'いま' then
        return {'時刻', {text=ime.date('%Y-%m-%d'), annotation='現在', learn=true}}
      end
    end)
    """)
    func key(_ k: String) -> Binding? { s.config.binding(s.state, k, context: s.context()) }
    #expect(key("d") == nil)
    #expect(key("e") == nil)
    #expect(key("a") == .commit("例"))
    s.insert("いま", literal: true)
    #expect(key("a") == nil)
    #expect(key("b") == .insert("いま！"))
    s.cycle()
    #expect(key("c") == .action(.commit))
    #expect(s.finish() == "時刻")
    #expect(history.choice("いま") == nil)
    s.insert("いま", literal: true)
    s.cycle()
    #expect(s.selectRow(1))
    let date = s.finish()
    #expect(date.count == 10)
    #expect(history.choice("いま") == date)
}

@MainActor @Test func filtersAndApplications() throws {
    let s = Session(history: History())
    s.applicationID = { "org.example.Editor" }
    s.config = try Configuration(script: """
    local ime = require('tanuime')
    ime.word('きゃっぷ','Cap')
    ime.candidates(function(ctx)
      if ctx.app == 'org.example.Editor' then return {{text='hat', annotation='英語'}} end
    end)
    ime.filter(function(ctx, list)
      if ctx.reading ~= 'きゃっぷ' then return {} end
      assert(list[1].source == 'lua' and list[1].annotation == '英語' and not list[1].learn)
      assert(list[2].source == 'user' and list[2].learn)
      local out = {list[2], list[1]}
      for _,v in ipairs(list) do
        if v.source ~= 'correction' then table.insert(out, v) end
      end
      return out
    end)
    """)
    s.insert("きゃっぷ", literal: true)
    s.cycle()
    let part = try #require(s.current)
    #expect(part.candidates.prefix(2) == ["Cap", "hat"])
    #expect(part.choices[1].annotation == "英語")
    #expect(!part.candidates.contains("ギャップ"))
    #expect(part.candidates.contains("キャップ"))
    #expect(Set(part.candidates).count == part.candidates.count)
    s.discard()
    s.insert("かな", literal: true)
    s.cycle()
    #expect(s.current?.candidates == ["かな"])
}

@MainActor @Test func romanExtensions() throws {
    let s = Session(history: History())
    s.config = try Configuration(script: """
    local ime = require('tanuime')
    ime.romaji("zj", "↓")
    ime.romaji("zk", "↑")
    ime.romaji("ka", "ヵ")
    """)
    func type(_ keys: String) { for c in keys { s.insert(String(c)) } }
    type("zjzkka")
    #expect(s.finish() == "↓↑ヵ")
    type("hannni")
    #expect(s.finish() == "はんに")
    type("hanni")
    #expect(s.finish() == "はんい")
    type("nihongo")
    s.move(-1)
    type("zj")
    #expect(s.display == "にほん↓ご")
    s.delete()
    #expect(s.display == "にほんご")
    s.discard()
    type("z")
    s.config = try Configuration(script: "require('tanuime').romaji('zj','左')")
    type("j")
    #expect(s.finish() == "↓")
    type("zj")
    #expect(s.finish() == "左")
}

@MainActor @Test func callbackRecovery() throws {
    let s = Session(history: History())
    s.config = try Configuration(script: """
    local ime = require("tanuime")
    ime.map("*", "a", function() table.move({}, 1, math.maxinteger, 1) end)
    ime.map("*", "b", function() return string.match(string.rep("x", 100), "x*x*x*x*x*x*x*x*y") end)
    ime.map("*", "c", function() return "cancel" end)
    ime.candidates(function() error("invalid") end)
    ime.filter(function() return {"invalid"} end)
    """)
    #expect(s.config.binding("idle", "a") == nil)
    #expect(s.config.binding("idle", "b") == nil)
    #expect(s.config.binding("idle", "c") == .action(.cancel))
    s.insert("にほんご", literal: true)
    s.cycle()
    #expect(s.current?.candidates.contains("日本語") == true)
}

@MainActor @Test func keyResolution() throws {
    let e = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control,
                                          timestamp: 0, windowNumber: 0, context: nil, characters: "\u{b}",
                                          charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40))
    #expect(Keymap.standard(e, state: "composing") == .katakana)
    let config = try Configuration(script: "require('tanuime').map('composing','<C-k>','hiragana')")
    #expect(config.binding("composing", Keymap.key(e)) == .action(.hiragana))
}

@MainActor @Test func unboundControlKeys() throws {
    let n = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control,
                                          timestamp: 0, windowNumber: 0, context: nil, characters: "\u{e}",
                                          charactersIgnoringModifiers: "n", isARepeat: false, keyCode: 45))
    #expect(Keymap.standard(n, state: "idle") == .pass)
    for state in ["composing", "converting", "kana"] {
        #expect(Keymap.standard(n, state: state) == .ignore)
    }
    let config = try Configuration(script: "require('tanuime').map('converting','<C-n>','next_candidate')")
    #expect(config.binding("converting", Keymap.key(n)) == .action(.nextCandidate))
}

@MainActor @Test func standardLibrariesAndModules() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try "require('tanuime').setup{page_size=5}".write(
        to: directory.appendingPathComponent("settings.lua"), atomically: true, encoding: .utf8)
    let config = try Configuration(script: """
    local ime = require('tanuime')
    ime.set_timeout{load_ms=1000}
    assert(require('os') == os and debug.getinfo and coroutine.create and package.loadlib)
    assert(os.execute('true'))
    local f = assert(io.tmpfile())
    f:write('ok')
    f:seek('set')
    assert(f:read('a') == 'ok')
    f:close()
    require('settings')
    """, directory: directory)
    #expect(config.pageSize == 5)
}

@MainActor @Test func dynamicTimeouts() throws {
    let config = try Configuration(script: """
    local ime = require('tanuime')
    for _,v in ipairs({{}, {bad=1}, {callback_ms=-1}, {load_ms=0.5}, {load_ms='5'}}) do
      assert(not pcall(ime.set_timeout, v))
    end
    local function work()
      local start = os.clock()
      while os.clock() - start < 0.02 do end
      return ime.commit('ok')
    end
    ime.set_timeout{load_ms=0, callback_ms=1}
    for i=1,3000000 do end
    ime.map('*','a', work)
    ime.map('*','b', function()
      ime.set_timeout{callback_ms=500}
      return work()
    end)
    ime.map('*','c', function()
      ime.set_timeout{callback_ms=1}
      return work()
    end)
    """)
    #expect(config.binding("idle", "a") == nil)
    #expect(config.binding("idle", "b") == .commit("ok"))
    #expect(config.binding("idle", "a") == .commit("ok"))
    #expect(config.binding("idle", "c") == nil)
}

@Test func beforeTextRange() {
    let suffix = String(repeating: "あ", count: 62) + "🦝"
    var reads = [NSRange]()
    let read = beforeTextProvider(position: { 70 }) { range in
        reads.append(range)
        return suffix
    }
    #expect(read() == suffix)
    #expect(read() == suffix)
    #expect(reads == [NSRange(location: 6, length: 64)])
    #expect(beforeTextProvider(position: { 0 }, substring: { _ in "unexpected" })() == "")
    #expect(beforeTextProvider(position: { NSNotFound }, substring: { _ in suffix })() == nil)
    #expect(beforeTextProvider(position: { 3 }, substring: { _ in "短い" })() == nil)
}

@MainActor @Test func luaBeforeText() throws {
    let s = Session(history: History())
    s.config = try Configuration(script: """
    local ime = require('tanuime')
    ime.map('*','a',function(ctx) return ime.commit(ctx.before_text or 'なし') end)
    ime.candidates(function(ctx) return {'通常', ctx.before_text .. ctx.reading} end)
    ime.filter(function(ctx, list)
      if ctx.before_text == '前🦝' then return {list[2]} end
      return list
    end)
    """)
    func key() -> Binding? { s.config.binding(s.state, "a", context: s.context()) }
    #expect(key() == .commit("なし"))
    s.beforeText = { "前🦝" }
    #expect(key() == .commit("前🦝"))
    s.insert("あと", literal: true)
    #expect(s.preview() == "前🦝あと")
    s.cycle()
    #expect(s.display == "前🦝あと")
    #expect(key() == .commit("前🦝"))
}

@Test func clipboardAPI() throws {
    let script = """
    local ime = require('tanuime')
    ime.map('idle', 'a', function()
      return ime.commit(ime.clipboard() or 'なし')
    end)
    """
    let directory = FileManager.default.temporaryDirectory
    let vm = try LuaRuntime(script, directory: directory) { buffer, capacity in
        LuaRuntime.copyClipboard("日本語🦝\nabc\0def", to: buffer, capacity: capacity)
    }
    #expect(vm.call(1, context: [:]) == [["commit", "日本語🦝\nabc\0def"]])
    let empty = try LuaRuntime(script, directory: directory) { _, _ in -1 }
    #expect(empty.call(1, context: [:]) == [["commit", "なし"]])
    var byte: UInt8 = 0
    #expect(LuaRuntime.copyClipboard(nil, to: &byte, capacity: 1) == -1)
    #expect(LuaRuntime.copyClipboard("", to: &byte, capacity: 1) == 0)
    #expect(LuaRuntime.copyClipboard("あ", to: &byte, capacity: 1) == -1)
}

@MainActor @Test func pinnedRanksOverrideHistory() throws {
    let history = History()
    let s = Session(history: history)
    s.config = try Configuration(script: """
    local ime = require("tanuime")
    ime.setup{page_size=2}
    ime.pin("しよう", "試用", 3)
    ime.pin("しよう", "仕様")
    ime.pin("しよう", "使用", 2)
    ime.word("しよう", "私用")
    ime.word("しよう", "仕様")
    """)
    for _ in 0..<3 {
        s.insert("しよう", literal: true)
        #expect(s.preview() == "仕様")
        s.cycle()
        let part = try #require(s.current)
        #expect(Array(part.candidates.prefix(4)) == ["仕様", "使用", "試用", "私用"])
        #expect(part.candidates.filter { $0 == "仕様" }.count == 1)
        #expect(part.choices.prefix(4).map(\.displayAnnotation) == ["📌", "📌", "📌", nil])
        s.cycle(2)
        #expect(s.selectRow(1))
        #expect(s.finish() == "私用")
        #expect(history.choice("しよう") == "私用")
    }
    s.insert("しよう", literal: true)
    s.cycle()
    #expect(s.markedText.string == "仕様")
    #expect(s.finish() == "仕様")
}

@MainActor @Test func sparsePinsAfterFiltering() throws {
    let s = Session(history: History())
    s.config = try Configuration(script: """
    local ime = require("tanuime")
    ime.pin("はしをわたる", "独自の表記", 99)
    ime.pin("はしをわたる", "123", 2)
    ime.candidates(function() return {"A", "B"} end)
    ime.filter(function(ctx, list) return {list[2], list[1]} end)
    """)
    s.insert("はしをわたる", literal: true)
    s.cycle()
    let part = try #require(s.current)
    #expect(part.candidates == ["B", "123", "A", "独自の表記"])
    #expect(part.choices[1].displayAnnotation == "📌  半角")
}

@MainActor @Test func invalidPins() {
    for rank in ["0", "-1", "1.5", "false", "'1'"] {
        #expect(throws: (any Error).self) {
            try Configuration(script: "require('tanuime').pin('しよう','仕様',\(rank))")
        }
    }
    for conflict in ["'使用',1", "'仕様',2"] {
        #expect(throws: (any Error).self) {
            try Configuration(script: "local ime=require('tanuime'); ime.pin('しよう','仕様'); ime.pin('しよう',\(conflict))")
        }
    }
}

@MainActor @Test func demotionSurvivesLearning() throws {
    let history = History()
    let s = Session(history: history)
    s.config = try Configuration(script: """
    local ime = require("tanuime")
    ime.word("しよう", "使用")
    ime.word("しよう", "仕様")
    ime.demote("しよう", "使用")
    """)
    s.insert("しよう", literal: true)
    #expect(s.preview() == "仕様")
    #expect(s.finish() == "しよう")
    for _ in 0..<2 {
        s.insert("しよう", literal: true)
        #expect(s.preview() == "仕様")
        s.cycle()
        #expect(s.markedText.string == "仕様")
        let part = try #require(s.current)
        #expect(part.choices.last?.displayAnnotation == "↓")
        #expect(part.candidates.filter { $0 == "使用" }.count == 1)
        s.cycle(-1)
        #expect(s.markedText.string == "使用")
        #expect(s.finish() == "使用")
        #expect(history.choice("しよう") == "使用")
    }
}

@MainActor @Test func demotionPreservesFilterOrderAndPinRank() throws {
    let s = Session(history: History())
    s.config = try Configuration(script: """
    local ime = require("tanuime")
    ime.candidates(function() return {"A", "B", "C", "D", "E"} end)
    ime.demote("あ", "A")
    ime.demote("あ", "C")
    ime.demote("あ", "E")
    ime.pin("あ", "P", 3)
    ime.filter(function(ctx, list) return {list[3], list[4], list[1], list[2]} end)
    """)
    s.insert("あ", literal: true)
    s.cycle()
    #expect(s.current?.candidates == ["D", "B", "P", "C", "A"])
}

@MainActor @Test func conflictingDemotions() {
    let pin = "ime.pin('あ','A')"
    let demote = "ime.demote('あ','A')"
    for rules in [[pin, demote], [demote, pin], [demote, demote]] {
        #expect(throws: (any Error).self) {
            try Configuration(script: "local ime=require('tanuime'); " + rules.joined(separator: "; "))
        }
    }
}

@MainActor @Test func wordPartOfSpeech() throws {
    let tagged = try Configuration(script: #"require("tanuime").word("たぬ", "TanuIME", "固有名詞")"#)
    let plain = try Configuration(script: #"require("tanuime").word("たぬ", "TanuIME")"#)
    #expect(plain.dictionaryEntries.isEmpty)
    let entry = try #require(tagged.dictionaryEntries.first)
    #expect(entry.ruby == "タヌ")
    #expect(entry.lcid == 1288 && entry.rcid == 1288)
    for config in [plain, tagged] {
        let session = Session(history: History())
        session.config = config
        session.insert("たぬ", literal: true)
        #expect(session.preview() == "TanuIME")
        #expect(session.finish() == "たぬ")
        session.insert("たぬ", literal: true)
        session.apply(.convert)
        #expect(session.current?.choices.first?.source == "user")
        #expect(session.current?.candidates.filter { $0 == "TanuIME" }.count == 1)
        #expect(session.finish() == "TanuIME")
    }
    for config in [tagged, plain, tagged] {
        let s = Session(history: History())
        s.config = config
        s.insert("たぬを", literal: true)
        s.apply(.convert)
        #expect((s.display == "TanuIMEを") == !config.dictionaryEntries.isEmpty)
    }
    #expect(throws: (any Error).self) {
        try Configuration(script: #"require("tanuime").word("たぬ", "TanuIME", "不明")"#)
    }
}

@MainActor @Test func automaticReload() async throws {
    let name = UUID().uuidString
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    let store = try #require(UserDefaults(suiteName: name))
    defer {
        store.removePersistentDomain(forName: name)
        try? FileManager.default.removeItem(at: url)
    }
    func save(_ value: String, atomic: Bool = true) throws {
        try "require('tanuime').romaji('zj','\(value)')".write(to: url, atomically: atomic, encoding: .utf8)
    }
    func waitFor(_ ready: () -> Bool) async throws {
        for _ in 0..<100 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(ready())
    }

    let settings = Settings(url: url, store: store)
    #expect(!settings.autoReload)
    settings.autoReload = true
    #expect(Settings(url: url, store: store).autoReload)
    var updates = 0
    settings.onAutomaticReload = { updates += 1 }
    try save("↓")
    try await waitFor { updates == 1 }
    let s = Session(history: settings.history)
    s.config = settings.current
    s.insert("z")

    try "!".write(to: url, atomically: true, encoding: .utf8)
    try await waitFor { settings.failed }
    #expect(settings.current.romanTable === s.config.romanTable)
    try save("左")
    try await waitFor { updates == 2 }
    #expect(!settings.failed)
    s.config = settings.current
    s.insert("j")
    #expect(s.finish() == "↓")
    s.insert("z")
    s.insert("j")
    #expect(s.finish() == "左")

    try save("右", atomic: false)
    try await waitFor { updates == 3 }
    settings.autoReload = false
    #expect(!Settings(url: url, store: store).autoReload)
    try save("上")
    try await Task.sleep(for: .seconds(1))
    #expect(updates == 3)
    settings.reload()
    s.config = settings.current
    s.insert("z")
    s.insert("j")
    #expect(s.finish() == "上")
}

@MainActor @Test func luaLoadDiagnostics() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let settings = Settings(url: url)
    for (code, detail) in [("!", "near"), ("error('設定エラー')", "設定エラー"),
                           ("ime.setup{page_size=0}", "page_size"), ("while true do end", "50 ms"),
                           ("ime.import_dictionary('words',{format='bad'})", "format"),
                           ("ime.map('*','a','bad')", "操作名"), ("ime.word('あ','亜','bad')", "品詞")] {
        try "local ime = require('tanuime')\n\(code)".write(to: url, atomically: true, encoding: .utf8)
        settings.reload()
        let message = try #require(settings.failure)
        #expect(message.contains("init.lua:2:"))
        #expect(message.contains(detail))
    }
    try "error({})".write(to: url, atomically: true, encoding: .utf8)
    settings.reload()
    #expect(settings.failure == "Lua エラー（メッセージなし）")
    try "".write(to: url, atomically: true, encoding: .utf8)
    settings.reload()
    #expect(!settings.failed)
}

@MainActor @Test func callbackNoticesUntilSuccessfulReload() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let script = """
    local ime = require('tanuime')
    ime.candidates(function(ctx)
      if ctx.reading == 'にほんご' then error('候補エラー') end
      return {'復旧'}
    end)
    ime.filter(function() while true do end end)
    ime.map('*','a',function() error('キーエラー') end)
    """
    try script.write(to: url, atomically: true, encoding: .utf8)
    var notices = [String]()
    let settings = Settings(url: url, onLuaError: { notices.append($0) })
    let session = Session(history: History())
    session.config = settings.current
    for _ in 0..<2 {
        for key in "nihongo" { session.insert(String(key)) }
        session.cycle()
        #expect(session.finish() == "日本語")
        #expect(settings.current.binding("idle", "a") == nil)
    }
    #expect(notices.count == 3)
    #expect(notices.contains { $0.contains("ime.candidates") && $0.contains("init.lua:3: 候補エラー") })
    #expect(notices.contains { $0.contains("ime.filter") && $0.contains("10 ms") })
    #expect(notices.contains { $0.contains("ime.map") && $0.contains("キーエラー") })
    #expect(settings.current.dynamic(["reading": "ほか"]).first?.text == "復旧")
    try "!".write(to: url, atomically: true, encoding: .utf8)
    settings.reload()
    #expect(settings.current.binding("idle", "a") == nil)
    #expect(notices.count == 3)
    try script.write(to: url, atomically: true, encoding: .utf8)
    settings.reload()
    #expect(settings.current.binding("idle", "a") == nil)
    #expect(notices.count == 4)
}
