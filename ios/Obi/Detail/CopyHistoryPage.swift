// 流转记录：一张副本从买入到售出、发货、退回的每一步，新的在上。对照 web/src/forms/detail/HistoryPage.tsx
// 和 web/src/components/HistoryTimeline。步骤由 ObiTrade 的 CopyHistory 从单据推出，这里不能修改；
// 点运输步骤打开那一批包裹，点售出步骤打开那笔交易。
import ObiCore
import ObiSync
import ObiTrade
import SwiftUI

struct CopyHistoryPage: View {
    let record: Record?
    let model: LedgerModel
    let covers: CoverLoader?
    @State private var today = TradeRules.today()
    @Environment(\.scenePhase) private var phase
    @State private var showUndone = false
    @State private var pendingShown = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        ObiDetailPage(title: "流转记录") {
            if let record {
                let history = CopyHistory(record: record, in: model.snapshot)
                let queued = TradeQueuePresentation(model.pending).entry(forCopy: record.id)
                let undone = history.groups.flatMap(\.steps).count(where: \.undone)
                if let queued {
                    TradeQueueRow(entry: queued, showSummary: false) { pendingShown = true }.entryTransition()
                }
                if LedgerModules(model.snapshot).acquisition,
                   let duration = HoldingDuration(record: record, history: history, today: today) {
                    summary(duration).entryTransition()
                }
                let gaps = HistoryInterval.timeline(history.groups, today: today)
                ForEach(history.groups.enumerated().reversed(), id: \.element.id) { index, group in
                    CopyHistoryCard(group: group, today: today, gaps: gaps[index], current: history.current, showUndone: showUndone, focus: record.id.map(CopyLink.init))
                        .entryTransition()
                }
                if undone > 0 {
                    Button { ObiHaptics.tick(); withAnimation(reduced ? nil : LedgerMotion.layout) { showUndone.toggle() } } label: {
                        Text(showUndone ? "收起已撤销的记录" : "已撤销的记录 \(undone) 条").contentTransition(.opacity)
                            .obiType(.control).foregroundStyle(ObiInk.muted)
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityValue(showUndone ? "已展开" : "已收起").entryTransition()
                }
            } else { ContentUnavailableView("记录不存在", systemImage: "opticaldisc") }
        }
        .toolbar(.hidden, for: .tabBar)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in today = TradeRules.today() }
        .onChange(of: phase, initial: true) { _, value in
            if value == .active { today = TradeRules.today() }
        }
        .ledgerAnimation(value: today)
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: model.tables.sales)
        .ledgerAnimation(value: model.tables.shipments)
        .ledgerAnimation(value: model.pending)
        .sheet(isPresented: $pendingShown) { NavigationStack { PendingOperationsView(model: model) } }
    }

    private func summary(_ duration: HoldingDuration) -> some View {
        let start = LedgerDate.day(duration.purchase, today: today)
        let end = duration.sale.map { LedgerDate.day($0, today: today) } ?? "今天"
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(duration.sale == nil ? "已持有" : "买入到售出").obiType(.body, .semibold)
                Text("\(start) → \(end)").obiType(.caption).foregroundStyle(ObiInk.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(String(duration.days)).obiType(.amount, .bold).monospacedDigit().contentTransition(.numericText())
                Text("天").obiType(.body, .semibold)
            }
            .fixedSize().foregroundStyle(ObiInk.highlight)
        }
        .padding(.horizontal, 14).padding(.vertical, 12).obiPanel(fill: ObiInk.wash)
        .accessibilityElement(children: .combine).ledgerAnimation(value: duration)
    }

    /// 详情页入口行右侧的短语：现在停在哪一步。
    static func entry(_ history: CopyHistory) -> String {
        guard let now = history.current else { return "" }
        return [now.date.isEmpty ? nil : LedgerDate.day(now.date), now.brief].compactMap { $0 }.joined(separator: " ")
    }
}

private struct CopyHistoryCard: View {
    let group: CopyHistoryGroup
    let today: String
    let gaps: [HistoryInterval?]
    let current: CopyHistoryStep?
    let showUndone: Bool
    let focus: CopyLink?
    @Environment(\.dynamicTypeSize) private var size

    private struct Row: Identifiable {
        let id: String
        let step: CopyHistoryStep
        let gap: HistoryInterval?
    }

    var body: some View {
        let rows = group.steps.enumerated().reversed().filter { showUndone || !$0.element.undone }
            .map { Row(id: "\($0.element.kind.rawValue)\($0.element.title)\($0.offset)", step: $0.element, gap: gaps[$0.offset]) }
        VStack(alignment: .leading, spacing: 10) {
            heading {
                Text(group.title).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                Text(group.note).obiType(.caption).foregroundStyle(ObiInk.muted).monospacedDigit()
                    .contentTransition(.numericText())
            }
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    step(row.step, gap: row.gap, last: row.id == rows.last?.id).entryTransition()
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .obiPanel(fill: ObiInk.track)
        .ledgerAnimation(value: group)
        .ledgerAnimation(value: gaps)
    }

    /// 标题与右侧金额，大字号改竖排。
    private func heading(@ViewBuilder content: () -> some View) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout { content() }
    }

    @ViewBuilder private func step(_ step: CopyHistoryStep, gap: HistoryInterval?, last: Bool) -> some View {
        let row = CopyHistoryRow(step: step, today: today, gap: gap, now: step == current, last: last)
        switch step.undone ? nil : step.source {
        case .shipment(let id):
            RouteLink(value: LedgerRoute.shipment(id, focus: focus)) { row }.buttonStyle(.plain).accessibilityHint("查看运输批次")
        case .sale(let id):
            RouteLink(value: LedgerRoute.sale(id)) { row }
                .buttonStyle(.plain).accessibilityHint("查看售出单")
        case nil: row
        }
    }
}
