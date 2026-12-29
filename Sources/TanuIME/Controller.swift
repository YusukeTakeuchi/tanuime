import InputMethodKit
import Carbon

enum JIS {
    static let japanese = "com.apple.inputmethod.Japanese"
    static let roman = "com.apple.inputmethod.Roman"

    static func letter(_ text: String, shifted: Bool) -> String? {
        guard text.count == 1, let c = text.first, c.isASCII && c.isLetter else { return nil }
        return shifted ? text.uppercased() : text.lowercased()
    }

    static func kanaShortcut(_ code: Int, flags: NSEvent.ModifierFlags) -> Session.Kana? {
        guard flags.intersection([.command, .option, .control, .shift]) == .control else { return nil }
        switch code {
        case kVK_ANSI_K: return .katakana
        case kVK_ANSI_J: return .hiragana
        default: return nil
        }
    }

    static func mode(_ code: Int) -> String? {
        switch code {
        case kVK_JIS_Eisu: return roman
        case kVK_JIS_Kana: return japanese
        default: return nil
        }
    }

    static func symbol(_ code: Int, shifted: Bool, characters: String) -> String? {
        switch code {
        case kVK_JIS_Yen: return shifted ? "|" : "¥"
        case kVK_JIS_Underscore: return shifted ? "_" : "\\"
        case kVK_JIS_KeypadComma: return ","
        default:
            // Use the keyboard layout's character for keys whose positions differ on US and JIS.
            return [",":"、", ".":"。", "-":"ー", "/":"・", "[":"「", "]":"」",
                    "{":"『", "}":"』", "?":"？", "!":"！", "~":"〜"][characters]
        }
    }
}

@objc(TanuInputController)
@MainActor
final class Controller: IMKInputController {
    private let session = Session()
    private var panel: CandidatePanel?
    private var roman = false
    private let replacement = NSRange(location: NSNotFound, length: 0)

    override func setValue(_ value: Any!, forTag tag: Int, client sender: Any!) {
        if tag == kTextServiceInputModePropertyTag, let mode = value as? String {
            commitComposition(sender)
            roman = mode == JIS.roman
        } else {
            super.setValue(value, forTag: tag, client: sender)
        }
    }

    override func deactivateServer(_ sender: Any!) {
        panel?.dismiss()
        super.deactivateServer(sender)
    }

    override func commitComposition(_ sender: Any!) {
        panel?.dismiss()
        guard !session.display.isEmpty, let client = sender as? IMKTextInput else { return }
        client.insertText(session.finish(), replacementRange: replacement)
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event, event.type == .keyDown, let client = sender as? IMKTextInput else { return false }
        let code = Int(event.keyCode)
        let shift = event.modifierFlags.contains(.shift)
        if let mode = JIS.mode(code) {
            commitComposition(sender)
            roman = mode == JIS.roman
            client.selectMode(mode)
            return true
        }
        guard !roman else { return false }
        if let kana = JIS.kanaShortcut(code, flags: event.modifierFlags) {
            guard !session.display.isEmpty else { return false }
            session.convertKana(kana)
            panel?.dismiss()
            client.setMarkedText(session.markedText, selectionRange: session.selection, replacementRange: replacement)
            return true
        }
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            commitComposition(sender)
            return false
        }
        let pending = !session.display.isEmpty
        if session.current != nil, session.current?.directKana == nil, !shift, let chars = event.characters,
           let number = Int(chars), (1...9).contains(number) {
            if session.selectRow(number - 1) { commitComposition(sender) }
            return true
        }
        switch code {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            commitComposition(sender)
            return pending
        case kVK_Delete where pending: session.delete()
        case kVK_Escape where pending: session.cancel()
        case kVK_Space where shift:
            if session.current != nil { commitComposition(sender) }
            if session.display.isEmpty {
                client.insertText(" ", replacementRange: replacement)
                return true
            }
            session.insert(" ", literal: true)
        case kVK_Space where pending: session.cycle()
        case kVK_DownArrow where pending: session.cycle()
        case kVK_UpArrow where pending: session.cycle(-1)
        case kVK_Tab where session.current != nil: session.move(shift ? -1 : 1)
        case kVK_LeftArrow where pending: session.move(-1, resize: shift)
        case kVK_RightArrow where pending: session.move(1, resize: shift)
        default:
            if session.current != nil { commitComposition(sender) }
            let chars = event.characters ?? ""
            if let symbol = JIS.symbol(code, shifted: shift, characters: chars) {
                session.insert(symbol, literal: true)
            } else if let letter = JIS.letter(chars, shifted: shift) {
                if shift {
                    commitComposition(sender)
                    client.insertText(letter, replacementRange: replacement)
                    return true
                }
                session.insert(letter)
            } else {
                commitComposition(sender)
                return false
            }
        }
        client.setMarkedText(session.markedText, selectionRange: session.selection, replacementRange: replacement)
        guard let segment = session.current, segment.directKana == nil else {
            panel?.dismiss()
            return true
        }
        var anchor = NSRect.zero
        _ = client.attributes(forCharacterIndex: session.selection.location, lineHeightRectangle: &anchor)
        if anchor == .zero { anchor.origin = NSEvent.mouseLocation }
        if panel == nil { panel = CandidatePanel() }
        panel?.show(segment, reading: session.readingHeader, at: anchor, clientLevel: Int(client.windowLevel())) { [weak self] offset in
            guard let self, self.session.selectRow(offset) else { return }
            self.commitComposition(self.client())
        }
        return true
    }
}
