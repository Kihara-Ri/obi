// 本机收件箱只带入查询框。用户核对后点查询才交给资料库。
import ObiSync
import SwiftUI

struct InboxView: View {
    let ledger: LedgerModel
    let covers: CoverLoader?
    @State private var items = [InboxItem]()
    @State private var error: String?
    @State private var loaded = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ObiList {
            if let error { Text(error).foregroundStyle(ObiInk.red).entryTransition() }
            if loaded && items.isEmpty && error == nil {
                ContentUnavailableView("收件箱为空", systemImage: "tray",
                    description: Text("从快捷指令存入文字，或粘贴条码、编号和专辑名。")).entryTransition()
            }
            Section {
                PasteButton(payloadType: String.self) { values in
                    guard let item = values.first.flatMap({ InboxItem($0) }) else {
                        error = "请粘贴较短的文字或链接"
                        return
                    }
                    Task {
                        do { try await Task.detached { try item.save() }.value; await reload() }
                        catch { self.error = error.localizedDescription }
                    }
                }
            } footer: {
                Text("仅保存在此 iPhone，不随账本切换。点选后可编辑查询内容，左滑删除。")
            }
            ForEach(items) { item in
                NavigationLink {
                    LookupRootView(model: ledger, covers: covers, initialInput: item.text)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.text).lineLimit(3)
                        Text(item.date, style: .date).obiType(.caption).foregroundStyle(ObiInk.muted)
                    }
                }
                .swipeActions(allowsFullSwipe: false) {
                    Button("删除", role: .destructive) {
                        Task {
                            do { try await Task.detached { try item.delete() }.value; await reload() }
                            catch { self.error = error.localizedDescription }
                        }
                    }
                }
            }
        }
        .navigationTitle("分享收件箱").navigationBarTitleDisplayMode(.inline)
        .task(id: phase) { if phase == .active { await reload() } }
        .refreshable { await reload() }
        .ledgerAnimation(value: items).ledgerAnimation(value: error).ledgerAnimation(value: loaded)
    }

    private func reload() async {
        do { items = try await Task.detached { try InboxItem.read() }.value; error = nil }
        catch { self.error = error.localizedDescription }
        loaded = true
    }
}
