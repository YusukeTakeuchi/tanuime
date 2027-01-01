import SwiftUI
import Carbon

private final class HistoryPanel: NSPanel {
    var model: HistoryModel?

    // NSPanel normally closes on Escape. A confirmation should only go back.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let model, model.pendingAll != nil,
           [kVK_Escape, kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode)) {
            model.pendingAll = nil
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
final class HistoryWindow: NSObject, NSWindowDelegate {
    static let shared = HistoryWindow()
    private var panel: NSPanel?

    func show() {
        let window = panel ?? makePanel()
        panel = window
        // TanuIME is a background app. Making the panel key alone can leave
        // it behind windows belonging to the active application.
        window.orderFrontRegardless()
        window.makeKey()
    }

    private func makePanel() -> HistoryPanel {
        // Keep the background input method from taking over the client app.
        let window = HistoryPanel(contentRect: NSRect(x: 0, y: 0, width: 680, height: 490),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
            backing: .buffered, defer: false)
        window.title = "学習履歴を管理"
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.delegate = self
        let model = HistoryModel(settings: .shared)
        window.model = model
        window.contentView = NSHostingView(rootView: HistoryView(model: model))
        window.center()
        return window
    }

    func windowWillClose(_ notification: Notification) {
        Settings.shared.history.onChange = nil
        panel = nil
    }
}

@MainActor
@Observable
final class HistoryModel {
    private let settings: Settings
    private(set) var snapshot: History.Snapshot
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            selection = nil
            results = snapshot.filtered(by: query)
        }
    }
    // Row selection must not repeat the search or recount hidden spellings.
    private(set) var results: (rows: [History.Row], hiddenCounts: [String: Int])
    var selection: History.Row.ID? {
        didSet {
            let count = selection.map { results.hiddenCounts[$0.reading] ?? 0 }
            if selectedHiddenCount != count { selectedHiddenCount = count }
        }
    }
    // nil means no selection. Moving between rows with the same warning
    // leaves the controls unchanged.
    private(set) var selectedHiddenCount: Int?
    var pendingAll: History.Snapshot?
    var message = ""

    init(settings: Settings) {
        self.settings = settings
        let initial = settings.history.snapshot()
        snapshot = initial
        results = initial.filtered(by: "")
        settings.history.onChange = { [weak self] in self?.refresh() }
    }

    var status: String {
        var details = [snapshot.persistent ? "保存済み" : "一時",
                       "読み \(snapshot.readingCount)件・表記 \(snapshot.rows.count)件"]
        if !settings.current.history { details.append("変換への反映・学習は停止中") }
        return details.joined(separator: "　")
    }

    private func refresh() {
        message = pendingAll == nil ? "" : "履歴または設定が変わったため、全件削除を中止しました。"
        pendingAll = nil
        selection = nil
        snapshot = settings.history.snapshot()
        results = snapshot.filtered(by: query)
    }

    var canDeleteAll: Bool { query.isEmpty && !snapshot.rows.isEmpty }

    func requestDeletion(_ target: History.Deletion, from displayed: History.Snapshot) {
        if case .all = target {
            if canDeleteAll { pendingAll = displayed }
            return
        }
        delete(target, from: displayed)
    }

    func confirmAll() {
        guard let displayed = pendingAll else { return }
        pendingAll = nil
        delete(.all, from: displayed)
    }

    private func delete(_ target: History.Deletion, from displayed: History.Snapshot) {
        if settings.history.delete(target, from: displayed) {
            message = "削除しました。辞書にある表記は引き続き候補に出ることがあります。"
        } else {
            refresh()
            message = "履歴が変わりました。もう一度選択してください。"
        }
    }
}

private struct HistoryView: View {
    @Bindable var model: HistoryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.status).font(.headline)
            if !model.snapshot.persistent {
                Text("保存済みの履歴は表示・削除されません。").foregroundStyle(.secondary)
            }
            if model.pendingAll != nil {
                Text("上記の履歴をすべて削除しますか？").font(.title2)
                Text("この操作は取り消せません。")
                Spacer()
                HStack {
                    Spacer()
                    Button("すべて削除", role: .destructive) { model.confirmAll() }
                    Button("キャンセル") { model.pendingAll = nil }
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                listing
            }
        }
        .padding(18)
        .frame(minWidth: 580, minHeight: 360)
    }

    private var listing: some View {
        let rows = model.results.rows
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("読みまたは表記で検索", text: $model.query)
                if !model.query.isEmpty {
                    Button("クリア") { model.query = "" }
                }
            }
            Table(rows, selection: $model.selection) {
                TableColumn("読み") { Text($0.id.reading).help($0.id.reading) }
                TableColumn("表記") { Text($0.id.text).help($0.id.text) }
                TableColumn("備考") { row in
                    Text([row.compound ? "文節を結合" : nil, row.active ? nil : "変換対象外"]
                        .compactMap { $0 }.joined(separator: "・"))
                }.width(160)
            }
            .overlay {
                if rows.isEmpty {
                    Text(model.snapshot.rows.isEmpty ? "学習履歴はありません" : "該当する履歴はありません")
                        .foregroundStyle(.secondary)
                }
            }
            HistoryActions(model: model)
        }
    }
}

private struct HistoryActions: View {
    let model: HistoryModel

    var body: some View {
        let displayed = model.snapshot
        let hidden = model.selectedHiddenCount
        return VStack(alignment: .leading, spacing: 12) {
            Group {
                if let hidden, hidden > 0 {
                    Text("「この読みを削除」は検索結果にない表記も含みます（\(hidden)件）。")
                } else if !model.message.isEmpty && hidden == nil {
                    Text(model.message)
                } else {
                    Text("表記・読みの削除は即時に反映されます。全件削除のみ確認画面が開きます。")
                }
            }
            .font(.callout).foregroundStyle((hidden ?? 0) > 0 ? .primary : .secondary)
            HStack {
                Button("選択した表記を削除", role: .destructive) {
                    if let selected = model.selection { model.requestDeletion(.entry(selected), from: displayed) }
                }.disabled(hidden == nil)
                Button("この読みを削除", role: .destructive) {
                    if let selected = model.selection { model.requestDeletion(.reading(selected.reading), from: displayed) }
                }.disabled(hidden == nil)
                Spacer()
                Button("履歴をすべて削除…") {
                    model.requestDeletion(.all, from: displayed)
                }.disabled(!model.canDeleteAll)
            }
        }
    }
}
