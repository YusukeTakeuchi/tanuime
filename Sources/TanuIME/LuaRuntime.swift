import CLua
import AppKit

enum ConfigError: Error { case invalid }

final class LuaRuntime {
    private let vm: OpaquePointer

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
            runtime_free(pointer)
            throw ConfigError.invalid
        }
        vm = pointer
    }

    deinit { runtime_free(vm) }

    func call(_ id: Int, context: [String: Any]) -> [[String]]? {
        let snapshot = context as NSDictionary
        let status = withExtendedLifetime(snapshot) {
            runtime_call(vm, Int32(id), Unmanaged.passUnretained(snapshot).toOpaque())
        }
        guard status == 0 else { return nil }
        return rows.filter { row in
            guard row[0] == "notify" else { return true }
            Notice.show(row[1])
            return false
        }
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

    nonisolated static func show(_ message: String) {
        Task { @MainActor in
            guard panel == nil, let screen = NSScreen.main else { return }
            let area = screen.visibleFrame
            let window = NSPanel(contentRect: NSRect(x: area.maxX - 340, y: area.maxY - 68,
                                                      width: 320, height: 48),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            let label = NSTextField(labelWithString: message)
            label.frame = NSRect(x: 12, y: 13, width: 296, height: 22)
            window.contentView?.addSubview(label)
            window.level = .floating
            window.ignoresMouseEvents = true
            panel = window
            window.orderFrontRegardless()
            try? await Task.sleep(for: .seconds(2))
            window.orderOut(nil)
            panel = nil
        }
    }
}
