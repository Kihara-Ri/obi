// 回收站的筛选、详情和恢复，对照 web/src/pages/{ShelfPage,ShelfResults}.tsx 和 settings/DataSettings.tsx。
import ObiCore
import ObiFlow
import ObiShelf
import ObiSync
import SwiftUI

struct TrashView: View {
    let ledger: LedgerModel

    @AppStorage("shelfMedium") private var medium = ShelfMedium.all
    @AppStorage("shelfDisplay") private var display = ShelfDisplay.list
    @State private var menu: ShelfMenu?
    @Environment(\.coverLoader) private var covers
    @State private var query = ""
    @State private var sort = ShelfSort.recentPurchase
    @State private var submission = FlowSubmission()

    var body: some View {
        let modules = LedgerModules(modules: ledger.tables.modules)
        let records = RecordGroups(records: ledger.tables.records)[.trash]
        let hasVinyl = ShelfMedium.hasVinyl(in: ledger.tables.records)
        let activeMedium: ShelfMedium = hasVinyl ? medium : .all
        let results = ShelfResults(records, query: query, medium: activeMedium, sort: sort,
                                   acquisition: modules.acquisition, trash: true)
        let queue = FlowQueuePresentation.operations(ledger.pending, paths: ["/api/bulk"], action: "restore")
        List {
            summary(results.totals.count).shelfInset(12)
            FlowQueueStatus(ledger: ledger, operations: queue).shelfInset()
            ShelfSearchField(prompt: ShelfPresentation.searchPrompt(acquisition: modules.acquisition), query: $query).shelfInset()
            ShelfToolbar(acquisition: modules.acquisition, listed: false, hasVinyl: hasVinyl,
                         menu: $menu, sort: $sort, medium: $medium, display: $display).shelfInset(12)
            if results.sections.isEmpty {
                empty(activeMedium).shelfInset()
            }
            ForEach(results.sections) { section in
                if section.id != .flat {
                    ShelfGroupHeader(section: section, acquisition: modules.acquisition)
                        .padding(.top, 12).padding(.bottom, 8).shelfInset(0).entryTransition()
                }
                if display == .cards {
                    ShelfCardGrid(records: section.records, grouped: section.id != .flat) { record in
                        card(record, modules: modules, queue: queue)
                    }
                    .entryTransition()
                } else {
                    ForEach(section.records.compactMap(ShelfEntry.init)) { entry in
                        row(entry, modules: modules, queue: queue).entryTransition()
                    }
                }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(ObiInk.page)
        .environment(\.defaultMinListRowHeight, 0).scrollDismissesKeyboard(.interactively)
        .modifier(ShelfFlip(display: display, covers: covers, synced: ledger.lastSynced))
        .modifier(ShelfOptionsLayer(acquisition: modules.acquisition, listed: false, menu: $menu, sort: $sort, medium: $medium))
        .navigationTitle("回收站").navigationBarTitleDisplayMode(.inline)
        .copyDetails(model: ledger, covers: covers)
        .refreshable { await ledger.refresh() }
        .ledgerAnimation(value: display)
        .flowFeedback(submission)
        .ledgerAnimation(value: results)
        .ledgerAnimation(value: queue)
        .ledgerAnimation(value: modules)
    }

    private func summary(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("回收站").webSize(WebMetric.caption).foregroundStyle(ObiInk.muted)
            Text(ShelfPresentation.count(count)).webSize(WebMetric.total, WebWeight.total).monospacedDigit()
                .foregroundStyle(ObiInk.text).contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, WebMetric.summaryX + 1).padding(.vertical, WebMetric.summaryY + 1)
        .obiPanel(WebMetric.summaryRadius).accessibilityElement(children: .combine)
    }

    private func empty(_ active: ShelfMedium) -> some View {
        let searching = query.whenFilled != nil, filtered = active != .all
        return ShelfEmptyRows(state: ShelfEmptyPresentation(
            title: searching ? "没有找到匹配的专辑" : filtered ? "这里没有\(active.label)" : "回收站是空的",
            resetTitle: searching ? "清除搜索" : filtered ? "看全部介质" : nil), icon: "trash") {
            if searching { query = "" } else { medium = .all }
        }
    }

    private func row(_ entry: ShelfEntry, modules: LedgerModules, queue: [PendingOperation]) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            RouteLink(value: entry.id) {
                ShelfAlbumRow(record: entry.record, covers: covers, lastSynced: ledger.lastSynced, acquisition: modules.acquisition)
            }
            .buttonStyle(.plain)
            restore(entry.record, queue: queue).buttonStyle(ObiActionStyle(primary: false))
        }
        .padding(.horizontal, 16).padding(.vertical, WebMetric.rowPadding)
        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 16 }.listRowSeparatorTint(ObiInk.line)
    }

    @ViewBuilder private func card(_ record: Record, modules: LedgerModules, queue: [PendingOperation]) -> some View {
        if let id = record.id {
            VStack(spacing: 0) {
                RouteLink(value: CopyLink(id)) {
                    ShelfCard(record: record, covers: covers, lastSynced: ledger.lastSynced, acquisition: modules.acquisition,
                              trading: modules.trading, circulation: modules.circulation, linksArtist: false)
                }
                .buttonStyle(.plain)
                restore(record, queue: queue).buttonStyle(DrawerButton()).padding(.horizontal, 10).padding(.bottom, 11)
            }
        }
    }

    @ViewBuilder private func restore(_ record: Record, queue: [PendingOperation]) -> some View {
        if let id = record.id {
            let waiting = FlowQueuePresentation.operations(queue, paths: ["/api/bulk"], id: id).contains { $0.state == .waiting }
            Button(waiting ? "已排队" : "恢复") {
                Task { _ = await submission.send({ try FlowPayload.restore(id: id) }, to: ledger) }
            }
            .disabled(waiting || submission.busy)
            .accessibilityLabel("恢复 " + (record.title?.whenFilled ?? "未命名专辑"))
        }
    }
}
