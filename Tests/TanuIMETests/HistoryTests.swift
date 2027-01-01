import Foundation
import Testing
@testable import TanuIME

@MainActor @Test func deleteLearnedSpelling() throws {
    let name = UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    let history = History(store: store)
    let session = Session(history: history)
    func typeHashi() {
        for key in "hashi" { session.insert(String(key)) }
    }
    for value in ["箸", "橋"] {
        typeHashi()
        session.cycle()
        let index = try #require(session.current?.candidates.firstIndex(of: value))
        session.cycle(index)
        #expect(session.finish() == value)
    }
    let original = history.snapshot()
    #expect(original.readingCount == 1)
    #expect(original.filtered(by: "はし").rows.map(\.id.text) == ["橋", "箸"])
    typeHashi()
    session.cycle()
    let key = try #require(original.filtered(by: "橋").rows.first?.id)
    #expect(history.delete(.entry(key), from: original))
    #expect(session.display == "橋")
    session.discard()
    typeHashi()
    #expect(session.preview() == "箸")
    #expect(session.finish() == "はし")
    typeHashi()
    session.cycle()
    #expect(session.display == "箸")
    #expect(History(store: store).choices("はし").map(\.text) == ["箸"])
    #expect(history.delete(.all, from: history.snapshot()))
    #expect(store.object(forKey: "Choices") == nil)
    #expect(History(store: store).snapshot().rows.isEmpty)
}

@Test func deletePreservesInactiveReadings() throws {
    let name = UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    let h = History(store: store)
    h.learn("きょう", "今日")
    h.learn("ほんじつ", "今日")
    h.learn("はし", "箸")
    h.learn("はし", "橋")
    h.configure(save: true, limit: 1)
    let snapshot = h.snapshot()
    #expect(snapshot.rows.map(\.active) == [true, true, false, false])
    #expect(h.delete(.reading("はし"), from: snapshot))
    #expect(h.choice("ほんじつ") == nil)
    #expect(h.snapshot().rows.map(\.id.reading) == ["ほんじつ", "きょう"])
    #expect(h.delete(.entry(.init(reading: "きょう", text: "今日")), from: h.snapshot()))
    #expect(store.array(forKey: "Choices") as? [[String]] == [["ほんじつ", "今日"]])
    #expect(h.delete(.all, from: h.snapshot()))
    #expect(store.object(forKey: "Choices") == nil)
}

@MainActor @Test func immediateDeletionAndStorageChanges() throws {
    let name = UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    defer {
        store.removePersistentDomain(forName: name)
        try? FileManager.default.removeItem(at: url)
    }
    let settings = Settings(url: url, store: store)
    let h = settings.history
    h.learn("はし", "箸")
    h.learn("はし", "橋")
    let model = HistoryModel(settings: settings)
    model.query = "橋"
    #expect(!model.canDeleteAll)
    model.requestDeletion(.all, from: model.snapshot)
    #expect(model.pendingAll == nil)
    #expect(model.snapshot.rows.count == 2)
    let key = try #require(model.results.rows.first?.id)
    model.selection = key
    model.requestDeletion(.entry(key), from: model.snapshot)
    #expect(model.selection == nil)
    #expect(h.choice("はし") == "箸")
    h.learn("はし", "橋")
    let before = model.snapshot
    model.selection = key
    h.learn("はし", "橋")
    #expect(model.selection == nil)
    model.requestDeletion(.entry(key), from: before)
    #expect(h.choice("はし") == "橋")
    model.query = ""
    #expect(model.canDeleteAll)
    model.requestDeletion(.all, from: model.snapshot)
    #expect(model.pendingAll != nil)
    #expect(h.choices("はし").count == 2)
    model.pendingAll = nil
    model.confirmAll()
    #expect(h.choices("はし").count == 2)
    model.requestDeletion(.all, from: model.snapshot)
    h.learn("はし", "橋")
    #expect(model.pendingAll == nil)
    model.requestDeletion(.all, from: model.snapshot)
    try "require('tanuime').setup{save_history=false}".write(to: url, atomically: true, encoding: .utf8)
    settings.reload()
    #expect(!model.snapshot.persistent)
    h.learn("はし", "橋")
    #expect(model.pendingAll == nil)
    model.confirmAll()
    #expect(model.snapshot.rows.count == 1)
    model.requestDeletion(.all, from: model.snapshot)
    #expect(model.snapshot.rows.count == 1)
    model.confirmAll()
    #expect(model.snapshot.rows.isEmpty)
    try "require('tanuime').setup{history=false}".write(to: url, atomically: true, encoding: .utf8)
    settings.reload()
    #expect(model.snapshot.persistent)
    #expect(model.snapshot.rows.count == 2)
    try "!".write(to: url, atomically: true, encoding: .utf8)
    settings.reload()
    #expect(settings.failed && !settings.historySuspended)
    model.query = "橋"
    model.requestDeletion(.reading("はし"), from: model.snapshot)
    #expect(h.choices("はし").isEmpty)
    #expect(!settings.current.history)
}

@MainActor @Test func historySelectionAndSearchResults() throws {
    let name = UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    let settings = Settings(url: FileManager.default.temporaryDirectory.appendingPathComponent(name), store: store)
    let history = settings.history
    history.learn("はし", "箸")
    history.learn("はし", "橋")
    history.learn("はしら", "柱")
    let model = HistoryModel(settings: settings)
    model.query = "橋"
    let bridge = try #require(model.results.rows.first?.id)
    model.selection = bridge
    #expect(model.results.rows.map(\.id) == [bridge])
    #expect(model.selectedHiddenCount == 1)
    history.learn("はし", "端")
    #expect(model.selection == nil)
    #expect(model.selectedHiddenCount == nil)
    model.selection = bridge
    #expect(model.selectedHiddenCount == 2)
    model.requestDeletion(.entry(bridge), from: model.snapshot)
    #expect(model.results.rows.isEmpty)
    model.query = "はし"
    #expect(model.results.rows.map(\.id.text) == ["端", "箸", "柱"])
    #expect(model.results.hiddenCounts.isEmpty)
    model.selection = model.results.rows.first?.id
    #expect(model.selectedHiddenCount == 0)
    model.selection = model.results.rows.last?.id
    #expect(model.selectedHiddenCount == 0)
    #expect(model.selection?.text == "柱")
    model.query = ""
    #expect(model.selectedHiddenCount == nil)
    #expect(model.selection == nil)
    #expect(model.results.rows.count == 3)
}
