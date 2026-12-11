// 回收站的筛选、详情和恢复，对照 web/src/pages/{ShelfPage,ShelfResults}.tsx 和 settings/DataSettings.tsx。
import ObiCore
import ObiFlow
import ObiShelf
import ObiSync
import SwiftUI

struct TrashView: View {
    let ledger: LedgerModel

    @AppStorage("shelfMedium") private var medium = ShelfMedium.all
    @State private var covers: CoverLoader
    @State private var query = ""
    @State private var sort = ShelfSort.recentPurchase
    @State private var submission = FlowSubmission()

    init(ledger: LedgerModel) {
        self.ledger = ledger
        _covers = State(initialValue: CoverLoader(ledger: ledger))
    }

    var body: some View {
        let modules = LedgerModules(ledger.snapshot)
        let records = RecordGroups(records: ledger.snapshot.records)[.trash]
        let hasVinyl = ShelfMedium.hasVinyl(in: ledger.snapshot.records)
        let activeMedium: ShelfMedium = hasVinyl ? medium : .all
        let results = ShelfResults(records, query: query, medium: activeMedium, sort: sort,
                                   acquisition: modules.acquisition, trash: true)
        let queue = FlowQueuePresentation.operations(ledger.pending, paths: ["/api/bulk"], action: "restore")
        List {
            LabeledContent("回收站", value: ShelfPresentation.count(results.totals.count))
                .contentTransition(.numericText())
            FlowQueueStatus(ledger: ledger, operations: queue)
            if results.sections.isEmpty {
                if query.whenFilled != nil {
                    ContentUnavailableView.search(text: query).entryTransition()
                } else {
                    let filtered = activeMedium != .all
                    let state = ShelfEmptyPresentation(title: filtered ? "这里没有\(activeMedium.label)" : "回收站是空的",
                                                       resetTitle: filtered ? "看全部介质" : nil)
                    ShelfEmptyRows(state: state, icon: "trash", clear: { medium = .all })
                }
            }
            ForEach(results.sections) { section in
                Section {
                    ForEach(section.records.compactMap(ShelfEntry.init)) { entry in
                        let record = entry.record
                        if let id = record.id {
                            let waiting = FlowQueuePresentation.operations(queue, paths: ["/api/bulk"], id: id)
                                .contains { $0.state == .waiting }
                            NavigationLink(value: entry.id) {
                                CopyRow(record: record, covers: covers, lastSynced: ledger.lastSynced,
                                        amount: modules.acquisition ? record.cost?.formatted(as: .cny) ?? "—" : nil,
                                        amountLabel: "成本")
                            }
                            .swipeActions(allowsFullSwipe: false) { restoreButton(id, waiting: waiting) }
                            .contextMenu { restoreButton(id, waiting: waiting) }
                            .entryTransition()
                        }
                    }
                } header: {
                    ShelfGroupHeader(section: section, acquisition: modules.acquisition)
                }
                .entryTransition()
            }
        }
        .navigationTitle("回收站")
        .searchable(text: $query, prompt: ShelfPresentation.searchPrompt(acquisition: modules.acquisition))
        .copyDetails(model: ledger, covers: covers)
        .refreshable { await ledger.refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShelfControls(acquisition: modules.acquisition, hasVinyl: hasVinyl, medium: $medium, sort: $sort)
            }
        }
        .flowFeedback(submission)
        .ledgerAnimation(value: results)
        .ledgerAnimation(value: queue)
        .ledgerAnimation(value: modules)
    }

    private func restoreButton(_ id: String, waiting: Bool) -> some View {
        Button("恢复", systemImage: "arrow.uturn.backward") {
            Task { _ = await submission.send({ try FlowPayload.restore(id: id) }, to: ledger) }
        }
        .disabled(waiting || submission.busy)
    }
}
