// 保留队列顺序并显示服务端拒绝原因，通过模型原样重试或确认放弃。
import ObiSync
import SwiftUI

struct PendingOperationsView: View {
    let model: LedgerModel

    @Environment(\.tradeContext) private var context
    @State private var edit: CopyEditRoute?
    @State private var discardCandidate: PendingOperation?
    @State private var retrying: Set<PendingOperation.ID> = []

    var body: some View {
        List {
            if model.pending.isEmpty {
                ContentUnavailableView("暂无待处理操作", systemImage: "tray")
            }
            ForEach(model.pending) { operation in
                VStack(alignment: .leading) {
                    Text(operation.summary)
                        .font(.headline)
                    Text(operation.createdAt.formatted(date: .numeric, time: .shortened))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    switch operation.state {
                    case .missingRecordID:
                        Label("已入库，服务器未返回副本编号。请在委托条目中选择已入库副本。", systemImage: "exclamationmark.circle")
                    case .awaitingReservationMatch:
                        Label("已入库，可在库存或找专辑确认关联。", systemImage: "questionmark.circle")
                    case .waiting:
                        Label("等待发送", systemImage: "clock")
                            .foregroundStyle(.secondary)
                    case .needsAttention(_, let message):
                        Label(message, systemImage: "exclamationmark.triangle")
                        if let id = operation.editRecordID,
                           let row = model.snapshot.records.first(where: { $0["id"]?.stringValue.map(CopyLink.init) == CopyLink(id) }),
                           row["status"]?.stringValue != "trash",
                           operation.path != "/api/records" || LedgerModules(model.snapshot).acquisition {
                            Button("按现值重做") { edit = CopyEditRoute(rejected: operation, row: row) }
                                .buttonStyle(.borderless)
                                .disabled(retrying.contains(operation.id))
                                .entryTransition()
                        }
                        Button("重试") {
                            Task { await retry(operation.id) }
                        }
                        .buttonStyle(.borderless)
                        .disabled(retrying.contains(operation.id))
                    }
                }
                .contentTransition(.opacity)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        discardCandidate = operation
                    } label: {
                        Label("放弃", systemImage: "trash")
                    }
                }
                .accessibilityAction(named: Text("放弃")) { discardCandidate = operation }
            }
        }
        .navigationTitle("待处理")
        .sheet(item: $edit) { route in
            CopyEditSheet(route: route, ledger: model, covers: context?.covers)
        }
        .ledgerAnimation(value: model.snapshot.cursor)
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: model.pending)
        .confirmationDialog("放弃这项操作？", isPresented: Binding(
            get: { discardCandidate != nil },
            set: { if !$0 { discardCandidate = nil } }
        ), titleVisibility: .visible, presenting: discardCandidate) { operation in
            Button("放弃", role: .destructive) { Task { await model.discard(operation.id) } }
            Button("取消", role: .cancel) {}
        } message: { operation in
            Text(operation.summary)
        }
    }

    private func retry(_ id: PendingOperation.ID) async {
        guard retrying.insert(id).inserted else { return }
        defer { retrying.remove(id) }
        await model.retry(id)
    }
}
