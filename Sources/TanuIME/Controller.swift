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
            if let mapped = [",":"、", ".":"。", "-":"ー", "/":"・", "[":"「", "]":"」",
                    "{":"『", "}":"』", "?":"？", "!":"！", "~":"〜"][characters] {
                return mapped
            }
            guard characters.count == 1, let c = characters.first, c.isASCII,
                  c.isNumber || c.isPunctuation || c.isSymbol else { return nil }
            return characters
        }
    }
}

// Share one lazy document lookup across all Lua callbacks for a key or preview.
func beforeTextProvider(position: @escaping () -> Int,
                        substring: @escaping (NSRange) -> String?) -> () -> String? {
    var fetched = false
    var result: String?
    return {
        if fetched { return result }
        fetched = true
        let end = position()
        guard end >= 0, end != NSNotFound else { return nil }
        if end == 0 {
            result = ""
        } else {
            let size = min(end, 64)
            let range = NSRange(location: end - size, length: size)
            if let text = substring(range), text.utf16.count == size {
                result = text
            }
        }
        return result
    }
}

@objc(TanuInputController)
@MainActor
final class Controller: IMKInputController {
    private let session = Session(history: Settings.shared.history)
    private var panel: CandidatePanel?
    private var previewTask: Task<Void, Never>?
    private var roman = false
    private var kanaPress = KanaPress()
    private var lastCommit: Reconversion?
    private var original: Reconversion?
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
        dismissCandidates()
        kanaPress = KanaPress()
        super.deactivateServer(sender)
        lastCommit = nil
    }

    override func commitComposition(_ sender: Any!) {
        dismissCandidates()
        guard !session.display.isEmpty, let client = sender as? IMKTextInput else { return }
        let reading = session.reading
        session.config = Settings.shared.current
        let text = session.finish()
        original = nil
        lastCommit = Reconversion(text: text, reading: reading)
        client.insertText(text, replacementRange: replacement)
    }

    private func textReader(_ client: IMKTextInput) -> (NSRange) -> String? {
        { range in
            var actual = NSRange(location: NSNotFound, length: 0)
            if let text = client.string(from: range, actualRange: &actual) {
                return actual == range ? text : nil
            }
            return client.attributedSubstring(from: range)?.string
        }
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event, event.type == .keyDown, let client = sender as? IMKTextInput else { return false }
        let code = Int(event.keyCode)
        let shift = event.modifierFlags.contains(.shift)
        let plainKana = code == kVK_JIS_Kana &&
            event.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty
        let doubleKana = kanaPress.register(kana: plainKana, repeatKey: event.isARepeat, time: event.timestamp)
        let substring = textReader(client)
        defer { session.beforeText = nil }
        if doubleKana, session.display.isEmpty {
            if let (target, range) = Reconversion.target(selection: client.selectedRange(), last: lastCommit,
                length: { client.length() }, substring: substring) {
                session.beforeText = beforeTextProvider(position: { range.location }, substring: substring)
                session.config = Settings.shared.current
                original = target
                session.insert(target.reading, literal: true)
                session.cycle()
                return update(client, replacing: range)
            }
            return true
        }
        if let mode = JIS.mode(code) {
            commitComposition(sender)
            if roman != (mode == JIS.roman) {
                roman = mode == JIS.roman
                client.selectMode(mode)
            }
            return true
        }
        guard !roman else { return false }
        let config = Settings.shared.current
        session.config = config
        let state = session.state
        session.beforeText = beforeTextProvider(position: {
            state == "idle" ? client.selectedRange().location : client.markedRange().location
        }, substring: substring)
        let binding = config.binding(state, Keymap.key(event), context: session.context())
            ?? Keymap.standard(event, state: state).map(Binding.action)
        let chars = event.characters ?? ""
        switch binding {
        case .commit(let text):
            dismissCandidates()
            original = nil
            session.discard()
            client.insertText(text, replacementRange: replacement)
            return true
        case .insert(let text):
            if session.current != nil { session.cancel() }
            session.insert(text, literal: true)
        case .action(.ignore):
            return true
        case .action(.pass):
            commitComposition(sender)
            return false
        case .action(.commit):
            commitComposition(sender)
            return state != "idle"
        case .action(.halfSpace):
            if session.current != nil { commitComposition(sender) }
            if session.display.isEmpty {
                client.insertText(" ", replacementRange: replacement)
                return true
            }
            session.insert(" ", literal: true)
        case nil:
            if state == "converting", !shift, let n = Int(chars), (1...9).contains(n) {
                if session.selectRow(n - 1) { commitComposition(sender) }
                return true
            }
            if session.current != nil { commitComposition(sender) }
            if let symbol = config.symbols[chars] ?? JIS.symbol(code, shifted: shift, characters: chars) {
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
        case .callback: return false
        case .action(let action):
            guard state != "idle" else { return false }
            if action == .cancel, let original {
                dismissCandidates()
                session.discard()
                lastCommit = original
                self.original = nil
                client.insertText(original.text, replacementRange: replacement)
                return true
            }
            session.apply(action)
        }
        if session.display.isEmpty { original = nil }
        return update(client, replacing: replacement)
    }

    private func dismissCandidates() {
        previewTask?.cancel()
        previewTask = nil
        panel?.dismiss()
    }

    private func update(_ client: IMKTextInput, replacing range: NSRange) -> Bool {
        client.setMarkedText(session.markedText, selectionRange: session.selection, replacementRange: range)
        previewTask?.cancel()
        if session.canPreview {
            Settings.shared.onAutomaticReload = { [weak self] in
                self?.dismissDisabledPreview()
            }
            if panel?.ignoresMouseEvents == false { panel?.dismiss() }
            // Coalesce rapid keystrokes before running dictionary and Lua lookups.
            previewTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self else { return }
                self.session.beforeText = beforeTextProvider(position: { client.markedRange().location },
                                                             substring: self.textReader(client))
                defer { self.session.beforeText = nil }
                guard let text = self.session.preview() else { return }
                var anchor = NSRect.zero
                _ = client.attributes(forCharacterIndex: 0, lineHeightRectangle: &anchor)
                guard anchor != .zero else {
                    self.panel?.dismiss()
                    return
                }
                if self.panel == nil { self.panel = CandidatePanel() }
                self.panel?.showPreview(text, at: anchor, clientLevel: Int(client.windowLevel()))
            }
            return true
        }
        guard let segment = session.current, segment.directKana == nil else {
            dismissCandidates()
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

    override func menu() -> NSMenu! {
        let menu = NSMenu()
        let settings = Settings.shared
        menu.addItem(withTitle: "設定ファイルを開く", action: #selector(editLua(_:)), keyEquivalent: "")
        let title = "設定を再読み込み" + (settings.failure.map { "（" + $0 + "）" } ?? "")
        menu.addItem(withTitle: title, action: #selector(reloadLua(_:)), keyEquivalent: "")
        let auto = menu.addItem(withTitle: "設定を自動再読み込み", action: #selector(toggleAutoReload(_:)), keyEquivalent: "")
        auto.state = settings.autoReload ? .on : .off
        let item = menu.addItem(withTitle: "Lua を一時的に無効化", action: #selector(toggleLua(_:)), keyEquivalent: "")
        item.state = settings.disabled ? .on : .off
        menu.addItem(.separator())
        let manage = menu.addItem(withTitle: "学習履歴を管理…", action: #selector(manageHistory(_:)), keyEquivalent: "")
        if settings.historySuspended {
            manage.title += "（設定エラー）"
            manage.action = nil
            manage.isEnabled = false
        }
        return menu
    }

    @objc func manageHistory(_ sender: Any?) {
        guard !Settings.shared.historySuspended else { return }
        HistoryWindow.shared.show()
    }

    @objc func editLua(_ sender: Any?) {
        let url = Settings.url
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: url.path) {
                try Data("local ime = require('tanuime')\n".utf8).write(to: url, options: .withoutOverwriting)
            }
            if !NSWorkspace.shared.open(url) { NSSound.beep() }
        } catch { NSSound.beep() }
    }

    @objc func reloadLua(_ sender: Any?) {
        Settings.shared.reload()
        if Settings.shared.failed { NSSound.beep() }
        dismissDisabledPreview()
    }

    @objc func toggleAutoReload(_ sender: Any?) {
        Settings.shared.autoReload.toggle()
    }

    private func dismissDisabledPreview() {
        if !Settings.shared.current.preview && session.state == "composing" {
            dismissCandidates()
        }
    }

    @objc func toggleLua(_ sender: Any?) {
        Settings.shared.disabled.toggle()
    }
}
