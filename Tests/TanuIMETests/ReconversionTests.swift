import Foundation
import Testing
@testable import TanuIME

@Test func doubleKana() {
    var key = KanaPress()
    func press(kana: Bool, repeatKey: Bool, time: TimeInterval) -> Bool {
        key.register(kana: kana, repeatKey: repeatKey, time: time)
    }
    #expect(!press(kana: true, repeatKey: false, time: 1))
    #expect(press(kana: true, repeatKey: false, time: 1.3))
    #expect(!press(kana: true, repeatKey: false, time: 1.4))
    #expect(!press(kana: true, repeatKey: false, time: 2))
    #expect(!press(kana: true, repeatKey: true, time: 2.1))
    #expect(!press(kana: true, repeatKey: false, time: 2.2))
    #expect(!press(kana: false, repeatKey: false, time: 2.3))
    #expect(!press(kana: true, repeatKey: false, time: 2.4))
}

private func target(_ document: NSString, _ position: Int, _ count: Int = 0,
                    last: Reconversion? = nil) -> (Reconversion, NSRange)? {
    Reconversion.target(selection: NSRange(location: position, length: count), last: last,
                        length: { document.length }, substring: { document.substring(with: $0) })
}

@MainActor @Test func committedReading() throws {
    let session = Session(history: History())
    session.insert("きょう", literal: true)
    session.cycle()
    let last = Reconversion(text: session.display, reading: session.reading)
    let doc = "🍎" + session.finish()
    let (word, range) = try #require(target(doc as NSString, doc.utf16.count, last: last))
    #expect(range == NSRange(location: 2, length: last.text.utf16.count))
    #expect(word.reading == "きょう")
    session.insert(word.reading, literal: true)
    session.cycle()
    #expect(session.state == "converting")
    #expect(session.current?.candidates.contains("今日") == true)
    #expect(target("abc", 3, last: last) == nil)
}

@Test func wordAtCaret() {
    for count in [0, 1] {
        let result = target("🍎変換する", 3, count)
        #expect(result?.0.reading == "へんかん")
        #expect(result?.1 == NSRange(location: 2, length: 2))
    }
    #expect(target("カナ", 0, 2)?.0.reading == "かな")
    #expect(target("", NSNotFound) == nil)
    #expect(target("漢、字", 0, 3) == nil)
}
