import InputMethodKit
import Carbon

enum JIS {
    static let japanese = "com.apple.inputmethod.Japanese"
    static let roman = "com.apple.inputmethod.Roman"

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

    override func commitComposition(_ sender: Any!) {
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
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            commitComposition(sender)
            return false
        }
        let pending = !session.display.isEmpty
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
            } else if chars.count == 1, let c = chars.first, c.isASCII && c.isLetter {
                session.insert(chars.lowercased())
            } else {
                commitComposition(sender)
                return false
            }
        }
        client.setMarkedText(session.display, selectionRange: session.selection, replacementRange: replacement)
        return true
    }
}
