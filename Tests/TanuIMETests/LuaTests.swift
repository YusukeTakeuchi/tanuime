import AppKit
import Testing
@testable import TanuIME

@MainActor @Test func staticSettings() throws {
    let history = History()
    let s = Session(history: history)
    s.config = try Configuration(script: """
    local ime = require("tanuime")
    ime.setup{history=false, page_size=2}
    ime.map("*", "<C-f>", "cursor_right")
    ime.unmap("idle", "<C-f>")
    ime.symbol(",", "，")
    for _,word in ipairs({"Tanu", "狸", "狸"}) do ime.word("たぬ", word) end
    """)
    #expect(s.config.symbols[","] == "，")
    #expect(s.config.binding(s.state, "<c-f>") == .pass)
    s.insert("たぬ", literal: true)
    #expect(s.config.binding(s.state, "<c-f>") == .cursorRight)
    s.apply(.convert)
    #expect(s.current?.page == 0..<2)
    #expect(s.display == "Tanu")
    #expect(s.selectRow(1))
    #expect(s.finish() == "狸")
    #expect(history.choice("たぬ") == nil)
}

@MainActor @Test func reloadAndLimits() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let settings = Settings(url: url)
    #expect(!settings.failed)
    try "require('tanuime').setup{page_size=4}".write(to: url, atomically: true, encoding: .utf8)
    settings.reload(url: url)
    #expect(settings.current.pageSize == 4)
    for invalid in ["!", "require('os')", "io.open('file')", "while true do end",
                    "string.rep('a', 10000000)", "require('tanuime').setup{page_size=0}"] {
        try invalid.write(to: url, atomically: true, encoding: .utf8)
        settings.reload(url: url)
        #expect(settings.failed)
        #expect(settings.current.pageSize == 4)
    }
    settings.disabled = true
    #expect(settings.current.pageSize == 9)
}
