import Foundation

struct KanaPress {
    private var first: TimeInterval?

    mutating func register(kana: Bool, repeatKey: Bool, time: TimeInterval) -> Bool {
        guard kana, !repeatKey else { first = nil; return false }
        if let start = first, (0...0.5).contains(time - start) {
            first = nil
            return true
        }
        first = time
        return false
    }
}

struct Reconversion {
    let text: String
    let reading: String

    // The client may have moved the caret or edited the document since the commit.
    static func target(selection: NSRange, last: Self?, length: () -> Int,
                       substring: (NSRange) -> String?) -> (Self, NSRange)? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.location <= Int.max - 256,
              (0...256).contains(selection.length) else { return nil }
        if let last, !last.text.isEmpty {
            let size = last.text.utf16.count
            let range = selection.length == 0
                ? NSRange(location: selection.location - size, length: size) : selection
            if range.location >= 0, range.length == size,
               let text = substring(range), last.text.utf16.elementsEqual(text.utf16) {
                return (last, range)
            }
        }

        // Look around the insertion point to include the rest of a partially selected word.
        let end = length()
        if end != NSNotFound, end >= NSMaxRange(selection) {
            let start = max(0, selection.location - 64)
            let stop = NSMaxRange(selection) + min(64, end - NSMaxRange(selection))
            let window = NSRange(location: start, length: stop - start)
            if window.length > 0, let context = substring(window), context.utf16.count == window.length,
               let tokenizer = tokenizer(context) {
                while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
                    let token = CFStringTokenizerGetCurrentTokenRange(tokenizer)
                    let range = NSRange(location: start + token.location, length: token.length)
                    if range.location > selection.location { break }
                    guard NSMaxRange(range) >= NSMaxRange(selection),
                          range.location != start || start == 0,
                          NSMaxRange(range) != stop || stop == end else { continue }
                    let word = (context as NSString).substring(with: NSRange(location: token.location, length: token.length))
                    if let reading = inferReading(word) {
                        return (Self(text: word, reading: reading), range)
                    }
                }
            }
        }
        guard selection.length > 0, let text = substring(selection), text.utf16.count == selection.length,
              let reading = inferReading(text) else { return nil }
        return (Self(text: text, reading: reading), selection)
    }

    private static func tokenizer(_ text: String) -> CFStringTokenizer? {
        CFStringTokenizerCreate(nil, text as CFString, CFRange(location: 0, length: text.utf16.count),
                                kCFStringTokenizerUnitWord, Locale(identifier: "ja") as CFLocale)
    }

    private static func inferReading(_ text: String) -> String? {
        let kana = text.applyingTransform(.hiraganaToKatakana, reverse: true) ?? text
        let isKana: (Character) -> Bool = { ("ぁ"..."ゖ").contains($0) || $0 == "ー" }
        if kana.allSatisfy(isKana) { return kana }
        guard text.unicodeScalars.contains(where: { $0.properties.isIdeographic }),
              let tokenizer = tokenizer(text) else { return nil }
        var result = ""
        var offset = 0
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let token = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            // Reject gaps rather than losing punctuation or whitespace.
            guard token.location == offset,
                  let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer,
                    kCFStringTokenizerAttributeLatinTranscription) as? String,
                  let reading = latin.applyingTransform(.latinToHiragana, reverse: false),
                  !reading.isEmpty, reading.allSatisfy(isKana) else { return nil }
            result += reading
            offset += token.length
        }
        return offset == text.utf16.count ? result : nil
    }
}
