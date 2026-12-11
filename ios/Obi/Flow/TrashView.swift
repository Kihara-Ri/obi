// 设置回收站的搜索、详情与逐张恢复，对照 web/src/pages/ShelfPage.tsx 和 settings/DataSettings.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct TrashView: View {
    let ledger: LedgerModel

    @State private var covers: CoverLoader
    @State private var query = ""
    @State private var sort = TrashReadModel.Sort.recentPurchase
    @State private var submission = FlowSubmission()

    init(ledger: LedgerModel) {
        self.ledger = ledger
        _covers = State(initialValue: CoverLoader(ledger: ledger))
    }

    var body: some View {
        let read = TrashReadModel(snapshot: ledger.snapshot)
        let modules = LedgerModules(ledger.snapshot)
        let records = read.results(query: query, sort: sort)
        let queue = FlowQueuePresentation.operations(ledger.pending, paths: ["/api/bulk"], action: "restore")
        List {
            FlowQueueStatus(ledger: ledger, operations: queue)
            if records.isEmpty {
                if read.count == 0 { ContentUnavailableView("回收站为空", systemImage: "trash").entryTransition() }
                else { ContentUnavailableView.search(text: query).entryTransition() }
            }
            ForEach(records, id: \.id) { record in
                if let id = record.id {
                    let waiting = FlowQueuePresentation.operations(queue, paths: ["/api/bulk"], id: id)
                        .contains { $0.state == .waiting }
                    NavigationLink(value: CopyLink(id)) {
                        CopyRow(record: record, covers: covers, lastSynced: ledger.lastSynced,
                                amount: modules.acquisition ? record.cost?.formatted(as: .cny) ?? "—" : nil,
                                amountLabel: "成本")
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        Button("恢复", systemImage: "arrow.uturn.backward") { restore(id) }
                            .disabled(waiting || submission.busy)
                    }
                    .contextMenu {
                        Button("恢复", systemImage: "arrow.uturn.backward") { restore(id) }
                            .disabled(waiting || submission.busy)
                    }
                    .entryTransition()
                }
            }
        }
        .navigationTitle("回收站")
        .searchable(text: $query, prompt: modules.acquisition ? "搜索专辑、艺人或渠道…" : "搜索专辑或艺人…")
        .copyDetails(model: ledger, covers: covers)
        .refreshable { await ledger.refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("排序方式", systemImage: "arrow.up.arrow.down") {
                    Picker("排序方式", selection: $sort) {
                        ForEach(TrashReadModel.Sort.options(acquisition: modules.acquisition), id: \.self) {
                            Text($0.label).tag($0)
                        }
                    }
                }
                .disabled(read.count == 0)
            }
        }
        .onChange(of: modules.acquisition, initial: true) { _, enabled in
            if !TrashReadModel.Sort.options(acquisition: enabled).contains(sort) { sort = .recentEntry }
        }
        .flowFeedback(submission)
        .ledgerAnimation(value: records)
        .ledgerAnimation(value: queue)
        .ledgerAnimation(value: modules)
    }

    private func restore(_ id: String) {
        Task { _ = await submission.send({ try FlowPayload.restore(id: id) }, to: ledger) }
    }
}
