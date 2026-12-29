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

@MainActor @Test func editing() {
    let s = Session(history: History())
    for c in "konnichiha" { s.insert(String(c)) }
    #expect(s.display == "こんにちは")
    s.delete()
    s.insert("わ", literal: true)
    #expect(s.finish() == "こんにちわ")
    s.insert("n")
    #expect(s.finish() == "ん")
}

@MainActor @Test func nasalBeforePunctuation() {
    let s = Session(history: History())
    for c in "hon" { s.insert(String(c)) }
    s.insert("。", literal: true)
    #expect(s.finish() == "ほん。")
    for c in "hannou" { s.insert(String(c)) }
    #expect(s.finish() == "はんのう")
}
