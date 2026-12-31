import Foundation
import Testing
@testable import TanuIME

private struct Fixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var config: URL { root.appendingPathComponent("init.lua") }

    init() throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent("dict"), withIntermediateDirectories: true)
    }

    func write(_ file: String, _ text: String, encoding: String.Encoding = .utf8) throws {
        try text.write(to: root.appendingPathComponent(file), atomically: true, encoding: encoding)
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

@MainActor @Test func importDictionariesInOrder() throws {
    let f = try Fixture()
    defer { f.remove() }
    try f.write("dict/words.txt", "\u{feff}# comment\r\nたぬ\t狸\t名詞\tメモ\r\nたぬ\t狸\r\n")
    try f.write("ms.txt", "!Microsoft IME Dictionary Tool\r\nたぬ\tタヌ\t名詞\r\n", encoding: .utf16)
    try f.write("words.csv", "reading,word\nたぬ,\"A, \"\"B\"\"\"\n")
    try f.write("init.lua", """
    local ime = require('tanuime')
    ime.word('たぬ', 'Tanu')
    ime.import_dictionary('dict/words.txt')
    ime.import_dictionary('ms.txt', {format='tsv'})
    ime.import_dictionary('words.csv')
    ime.filter(function(ctx,list)
      local out = {}
      for _,c in ipairs(list) do if c.source == 'user' then table.insert(out,c) end end
      return out
    end)
    """)
    let session = Session(history: History())
    session.config = try Configuration(file: f.config)
    session.insert("たぬ", literal: true)
    session.cycle()
    #expect(session.current?.candidates == ["Tanu", "狸", "タヌ", "A, \"B\""])
    #expect(session.selectRow(1))
    #expect(session.finish() == "狸")
    session.insert("たぬ", literal: true)
    session.cycle()
    #expect(session.display == "狸")
}

@Test func skkAndLegacyEncodings() throws {
    let f = try Fixture()
    defer { f.remove() }
    try f.write("skk", ";; okuri-ari entries.\nうごk /動/[く/動/]/\n;; okuri-nasi entries.\nたぬ /狸;動物/タヌ/(concat 1)/\n", encoding: .japaneseEUC)
    try f.write("sjis", "にほん\t日本\n", encoding: .shiftJIS)
    try f.write("init.lua", """
    local ime = require('tanuime')
    ime.import_dictionary('skk', {encoding='euc-jp'})
    ime.import_dictionary('sjis', {encoding='shift_jis'})
    """)
    let config = try Configuration(file: f.config)
    #expect(config.words["うごk"] == nil)
    #expect(config.words["たぬ"]?.map(\.text) == ["狸", "タヌ"])
    #expect(config.words["たぬ"]?.first?.annotation == "動物")
    #expect(config.words["にほん"]?.first?.text == "日本")
}

@MainActor @Test func dictionaryReloadIsAtomic() throws {
    let f = try Fixture()
    defer { f.remove() }
    try f.write("init.lua", "require('tanuime').import_dictionary('words')")
    try f.write("words", "たぬ\t狸")
    let settings = Settings(url: f.config)
    #expect(!settings.failed)
    try f.write("words", "たぬ\t別\ninvalid")
    settings.reload(url: f.config)
    #expect(settings.failure?.contains("init.lua:1:") == true)
    #expect(settings.failure?.contains("2 行目") == true)
    try FileManager.default.createSymbolicLink(atPath: f.root.appendingPathComponent("link").path,
                                               withDestinationPath: "words")
    try f.write("words", "たぬ\t新")
    for path in ["missing", "link", "../words", f.root.appendingPathComponent("words").path, "dict"] {
        try f.write("init.lua", "require('tanuime').import_dictionary('\(path)')")
        settings.reload(url: f.config)
        #expect(settings.failed)
        #expect(settings.current.words["たぬ"]?.first?.text == "狸")
    }
    try f.write("init.lua", "require('tanuime').import_dictionary('words')")
    settings.reload(url: f.config)
    #expect(!settings.failed)
    #expect(settings.current.words["たぬ"]?.first?.text == "新")
}
