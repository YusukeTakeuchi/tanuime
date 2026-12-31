import CLua
import AppKit

enum ConfigError: Error { case invalid, lua(String) }

final class LuaRuntime {
    private let vm: OpaquePointer
    var onFailure: ((String) -> Void)?
    private var reported = Set<String>()

    private static func diagnostic(_ vm: OpaquePointer) -> String {
        var size = 0
        var message = ""
        if let bytes = runtime_error(vm, &size) {
            let buffer = UnsafeRawBufferPointer(start: bytes, count: min(size, 1024))
            message = String(decoding: buffer, as: UTF8.self)
                .components(separatedBy: .controlCharacters).filter { !$0.isEmpty }.joined(separator: " ")
        }
        let limit = runtime_timeout_ms(vm)
        if limit > 0 { message = "実行時間の上限（\(limit) ms）を超えました。 " + message }
        if message.isEmpty { return "Lua エラー（メッセージなし）" }
        return message.count > 200 ? String(message.prefix(199)) + "…" : message
    }

    static func copyClipboard(_ text: String?, to buffer: UnsafeMutablePointer<UInt8>?, capacity: Int) -> Int {
        guard var text, let buffer else { return -1 }
        return text.withUTF8 { bytes in
            guard bytes.count <= capacity else { return -1 }
            if let base = bytes.baseAddress { buffer.update(from: base, count: bytes.count) }
            return bytes.count
        }
    }

    init(_ script: String, directory: URL, clipboard: ClipboardReader = { buffer, capacity in
        LuaRuntime.copyClipboard(NSPasteboard.general.string(forType: .string), to: buffer, capacity: capacity)
    }) throws {
        guard script.utf8.count <= 262144, let pointer = runtime_new(clipboard) else { throw ConfigError.invalid }
        guard runtime_load(pointer, luaAPI, script, script.utf8.count, directory.path) == 0 else {
            let message = Self.diagnostic(pointer)
            runtime_free(pointer)
            throw ConfigError.lua(message)
        }
        vm = pointer
    }

    deinit { runtime_free(vm) }

    func call(_ id: Int, context: [String: Any]) -> [[String]]? {
        let snapshot = context as NSDictionary
        let status = withExtendedLifetime(snapshot) {
            runtime_call(vm, Int32(id), Unmanaged.passUnretained(snapshot).toOpaque())
        }
        guard status == 0 else {
            let name = id == -1 ? "filter" : id == 0 ? "candidates" : "map"
            if reported.insert(name).inserted {
                onFailure?("ime.\(name) の実行に失敗しました。\n" + Self.diagnostic(vm))
            }
            return nil
        }
        return rows.filter { row in
            guard row[0] == "notify" else { return true }
            Notice.show(row[1])
            return false
        }
    }

    func configurationError(at index: Int, _ message: String) -> ConfigError {
        var length = 0
        guard let p = runtime_field(vm, Int32(index + 1), 0, &length) else { return .lua(message) }
        let location = String(decoding: UnsafeRawBufferPointer(start: p, count: length), as: UTF8.self)
        return .lua(location + message)
    }

    var rows: [[String]] {
        (0..<runtime_count(vm)).map { index in
            var row = [String]()
            var length = 0
            while let p = runtime_field(vm, Int32(index + 1), Int32(row.count + 1), &length) {
                row.append(String(decoding: UnsafeRawBufferPointer(start: p, count: length), as: UTF8.self))
            }
            return row
        }
    }
}

@MainActor
enum Notice {
    private static var panel: NSPanel?

    private static var pendingErrors = [String]()

    nonisolated static func showError(_ message: String) {
        Task { @MainActor in
            if panel != nil {
                pendingErrors.append(message)
            } else {
                present(message, error: true)
            }
        }
    }

    nonisolated static func show(_ message: String) {
        Task { @MainActor in present(message, error: false) }
    }

    private static func present(_ message: String, error: Bool) {
        guard panel == nil, let screen = NSScreen.main else { return }
        let area = screen.visibleFrame
        let width: CGFloat = error ? 420 : 320
        let height: CGFloat = error ? 100 : 48
        let window = NSPanel(contentRect: NSRect(x: area.maxX - width - 20, y: area.maxY - height - 20,
                                                 width: width, height: height),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let label = NSTextField(wrappingLabelWithString: message)
        label.maximumNumberOfLines = error ? 4 : 1
        label.lineBreakMode = error ? .byCharWrapping : .byTruncatingTail
        label.cell?.truncatesLastVisibleLine = true
        label.frame = NSRect(x: 12, y: 13, width: width - 24, height: height - 26)
        window.contentView?.addSubview(label)
        window.level = .floating
        window.ignoresMouseEvents = true
        panel = window
        window.orderFrontRegardless()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(error ? 5 : 2))
            window.orderOut(nil)
            panel = nil
            if !pendingErrors.isEmpty { present(pendingErrors.removeFirst(), error: true) }
        }
    }
}
