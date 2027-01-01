import SwiftUI
import Carbon

private final class HistoryPanel: NSPanel {
    var model: HistoryModel?

    // NSPanel normally closes on Escape. A confirmation should only go back.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let model, model.pending != nil,
           [kVK_Escape, kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode)) {
            model.pending = nil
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
final class HistoryModel: ObservableObject {
    private let settings: Settings
    @Published private(set) var snapshot: History.Snapshot
    @Published var query = "" {
        didSet { if query != oldValue { selection = nil } }
    }
    @Published var selection: History.Row.ID?
    @Published var pending: History.Deletion?
    @Published var message = ""

    init(settings: Settings) {
        self.settings = settings
        snapshot = settings.history.snapshot()
        settings.history.onChange = { [weak self] in self?.refresh() }
    }

    var status: String {
        var details = [snapshot.persistent ? "保存済み" : "一時",
                       "読み \(snapshot.readingCount)件・表記 \(snapshot.rows.count)件"]
        if !settings.current.history { details.append("変換への反映・学習は停止中") }
        return details.joined(separator: "　")
    }

    private func refresh() {
        if pending != nil {
            pending = nil
            message = "履歴または設定が変わったため削除を中止しました。もう一度選択してください。"
        }
        selection = nil
        snapshot = settings.history.snapshot()
    }

    func confirm() {
        guard let pending else { return }
        self.pending = nil
        if settings.history.delete(pending, from: snapshot) {
            message = "削除しました。辞書にある表記は引き続き候補に出ることがあります。"
        } else {
            refresh()
            message = "履歴が変わりました。もう一度選択してください。"
        }
    }
}

private struct HistoryView: View {
    @ObservedObject var model: HistoryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.status).font(.headline)
            if !model.snapshot.persistent {
                Text("保存済みの履歴は表示・削除されません。").foregroundStyle(.secondary)
            }
            if let pending = model.pending {
                confirmation(pending)
            } else {
                listing
            }
        }
        .padding(18)
        .frame(minWidth: 580, minHeight: 360)
    }

    private var listing: some View {
        let rows = model.snapshot.filtered(by: model.query)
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
            Text(model.message.isEmpty ? "読みごとに最近学習した順で表示します。" : model.message)
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("選択した表記を削除…") {
                    if let id = model.selection { model.pending = .entry(id) }
                }.disabled(model.selection == nil)
                Button("この読みを削除…") {
                    if let id = model.selection { model.pending = .reading(id.reading) }
                }.disabled(model.selection == nil)
                Spacer()
                Button("履歴をすべて削除…") { model.pending = .all }
                    .disabled(!model.query.isEmpty || rows.isEmpty)
            }
        }
    }

    private func confirmation(_ target: History.Deletion) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            switch target {
            case .all:
                Text("上記の履歴をすべて削除しますか？").font(.title2)
                Spacer()
            case .entry, .reading:
                Text("次の履歴を削除しますか？").font(.title2)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(model.snapshot.rows.filter { target.matches($0.id) }) { row in
                            Text("\(row.id.reading) → \(row.id.text)")
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Text("この操作は取り消せません。").bold()
            HStack {
                Spacer()
                Button("削除", role: .destructive) { model.confirm() }
                Button("キャンセル") { model.pending = nil }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}
