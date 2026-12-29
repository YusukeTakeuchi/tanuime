import CLua
import Foundation

enum ConfigError: Error { case invalid }

final class LuaRuntime {
    private let vm: OpaquePointer

    init(_ script: String) throws {
        guard script.utf8.count <= 262144, let pointer = runtime_new() else { throw ConfigError.invalid }
        guard runtime_load(pointer, luaAPI, script, script.utf8.count) == 0 else {
            runtime_free(pointer)
            throw ConfigError.invalid
        }
        vm = pointer
    }

    deinit { runtime_free(vm) }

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
