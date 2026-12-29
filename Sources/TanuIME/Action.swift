import Carbon
import AppKit

enum Action: String {
    case commit, cancel, convert, backspace, hiragana, katakana, pass, ignore
    case nextCandidate = "next_candidate", prevCandidate = "prev_candidate"
    case nextSegment = "next_segment", prevSegment = "prev_segment"
    case expandSegment = "expand_segment", shrinkSegment = "shrink_segment"
    case cursorLeft = "cursor_left", cursorRight = "cursor_right"
    case halfSpace = "half_space"
}

enum Keymap {
    static func key(_ event: NSEvent) -> String {
        let flags = event.modifierFlags
        var prefix = ""
        if flags.contains(.control) { prefix += "c-" }
        if flags.contains(.option) { prefix += "a-" }
        if flags.contains(.command) { prefix += "d-" }
        if flags.contains(.shift) { prefix += "s-" }
        let name: String
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter: name = "return"
        case kVK_Space: name = "space"
        case kVK_Delete: name = "backspace"
        case kVK_Escape: name = "esc"
        case kVK_Tab: name = "tab"
        case kVK_LeftArrow: name = "left"
        case kVK_RightArrow: name = "right"
        case kVK_UpArrow: name = "up"
        case kVK_DownArrow: name = "down"
        default:
            let letter = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if prefix.isEmpty { return letter }
            name = letter
        }
        return "<" + prefix + name + ">"
    }

    static func standard(_ event: NSEvent, state: String) -> Action? {
        let flags = event.modifierFlags
        let code = Int(event.keyCode)
        if let kana = JIS.kanaShortcut(code, flags: flags) {
            return kana == .hiragana ? .hiragana : .katakana
        }
        if !flags.intersection([.command, .option]).isEmpty { return .pass }
        if flags.contains(.control) { return state == "idle" ? .pass : .ignore }
        let shift = flags.contains(.shift)
        if code == kVK_Space && shift { return .halfSpace }
        guard state != "idle" else { return nil }
        let segments = state != "composing"
        switch code {
        case kVK_Return, kVK_ANSI_KeypadEnter: return .commit
        case kVK_Delete: return .backspace
        case kVK_Escape: return .cancel
        case kVK_Space, kVK_DownArrow: return .nextCandidate
        case kVK_UpArrow: return .prevCandidate
        case kVK_Tab where segments: return shift ? .prevSegment : .nextSegment
        case kVK_LeftArrow: return segments ? (shift ? .shrinkSegment : .prevSegment) : .cursorLeft
        case kVK_RightArrow: return segments ? (shift ? .expandSegment : .nextSegment) : .cursorRight
        default: return nil
        }
    }
}

extension Session {
    func apply(_ action: Action) {
        switch action {
        case .cancel: cancel()
        case .backspace: delete()
        case .convert, .nextCandidate: cycle()
        case .prevCandidate: cycle(-1)
        case .hiragana: convertKana(.hiragana)
        case .katakana: convertKana(.katakana)
        case .nextSegment where current != nil, .cursorRight where current == nil: move(1)
        case .prevSegment where current != nil, .cursorLeft where current == nil: move(-1)
        case .expandSegment where current != nil: move(1, resize: true)
        case .shrinkSegment where current != nil: move(-1, resize: true)
        default: break
        }
    }
}
