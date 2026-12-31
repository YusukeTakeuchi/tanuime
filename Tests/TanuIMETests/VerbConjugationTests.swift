import Testing
@testable import TanuIME

@Test func verbEndings() throws {
    for (reading, word, base, stem, cid) in [
        ("かう", "買う", 817, "買っ", 829), ("かく", "書く", 679, "書い", 687),
        ("およぐ", "泳ぐ", 723, "泳い", 727), ("はなす", "話す", 731, "話し", 735),
        ("まつ", "待つ", 738, "待っ", 742), ("しぬ", "死ぬ", 746, "死ん", 750),
        ("あそぶ", "遊ぶ", 754, "遊ん", 758), ("よむ", "読む", 762, "読ん", 766),
        ("はしる", "走る", 772, "走っ", 786), ("いく", "行く", 695, "行っ", 703),
        ("とう", "問う", 802, "問う", 810), ("ぐぐる", "ググル", 772, "ググッ", 786)
    ] {
        let config = try Configuration(script: "require('tanuime').word('\(reading)','\(word)','五段活用')")
        let entries = config.dictionaryEntries
        #expect(entries.contains { $0.word == word && $0.lcid == base })
        #expect(entries.contains { $0.word == stem && $0.lcid == cid })
        #expect(entries.allSatisfy { $0.lcid == $0.rcid && $0.mid == 501 && $0.value() == -5 })
        #expect(config.words.count == 1)
    }
}

@Test func verbConnectionIDs() throws {
    let config = try Configuration(script: """
    local ime = require("tanuime")
    ime.word("ぐぐる", "ググる", "五段活用")
    ime.word("たべる", "食べる", "一段活用")
    """)
    let entries = config.dictionaryEntries
    #expect(entries.count == 20)
    #expect(entries.filter { $0.ruby == "ググレ" && $0.word == "ググれ" }.map(\.lcid) == [768, 784])
    #expect(entries.filter { $0.ruby == "タベ" && $0.word == "食べ" }.map(\.lcid) == [622, 625])
    #expect(entries.contains { $0.ruby == "タベル" && $0.lcid == 619 })
    #expect(entries.contains { $0.ruby == "タベロ" && $0.word == "食べろ" && $0.lcid == 623 })
}

@Test func invalidVerbEndings() {
    for args in ["'かく','書く','一段活用'", "'る','る','一段活用'",
                 "'よむ','読むる','五段活用'", "'たべ','食べ','五段活用'"] {
        #expect(throws: (any Error).self) {
            try Configuration(script: "require('tanuime').word(\(args))")
        }
    }
}

@MainActor @Test func verbConversion() throws {
    let config = try Configuration(script: """
    local ime = require("tanuime")
    ime.word("ぐぐる", "ググる", "五段活用")
    ime.word("たべる", "食べる", "一段活用")
    ime.word("たぬる", "タヌる", "五段活用")
    ime.word("たぬべる", "タヌべる", "一段活用")
    """)
    for (reading, result) in [("ぐぐった", "ググった"), ("ぐぐらない", "ググらない"), ("たべます", "食べます"),
                              ("たぬる", "タヌる"), ("たぬった", "タヌった"), ("たぬらない", "タヌらない"),
                              ("たぬべる", "タヌべる"), ("たぬべた", "タヌべた"), ("たぬべます", "タヌべます")] {
        let s = Session(history: History())
        s.config = config
        s.insert(reading, literal: true)
        #expect(s.preview() == result)
        #expect(s.finish() == reading)
        s.insert(reading, literal: true)
        s.apply(.convert)
        #expect(s.display == result)
        #expect(s.finish() == result)
    }
}
