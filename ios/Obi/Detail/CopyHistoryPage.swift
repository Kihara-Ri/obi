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
                ForEach(history.groups.reversed()) { group in
                    CopyHistoryCard(group: group, current: history.current, showUndone: showUndone, ledger: model, covers: covers)
                        .entryTransition()
                }
                if undone > 0 {
                    Button { withAnimation(reduced ? nil : LedgerMotion.layout) { showUndone.toggle() } } label: {
                        Text(showUndone ? "收起已撤销的记录" : "已撤销的记录 \(undone) 条").contentTransition(.opacity)
                            .obiType(.control).foregroundStyle(ObiInk.muted)
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityValue(showUndone ? "已展开" : "已收起").entryTransition()
                }
            } else { ContentUnavailableView("记录不存在", systemImage: "opticaldisc") }
        }
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: model.tables.sales)
        .ledgerAnimation(value: model.tables.shipments)
        .ledgerAnimation(value: model.pending)
        .sheet(isPresented: $pendingShown) { NavigationStack { PendingOperationsView(model: model) } }
    }

    /// 详情页入口行右侧的短语：现在停在哪一步。
    static func entry(_ history: CopyHistory) -> String {
        guard let now = history.current else { return "" }
        return [now.date.isEmpty ? nil : LedgerDate.day(now.date), now.brief].compactMap { $0 }.joined(separator: " ")
    }
}

private struct CopyHistoryCard: View {
    let group: CopyHistoryGroup
    let current: CopyHistoryStep?
    let showUndone: Bool
    let ledger: LedgerModel
    let covers: CoverLoader?
    @Environment(\.dynamicTypeSize) private var size

    private struct Row: Identifiable {
        let id: String
        let step: CopyHistoryStep
    }

    var body: some View {
        let rows = group.steps.enumerated().reversed().filter { showUndone || !$0.element.undone }
            .map { Row(id: "\($0.element.kind.rawValue)\($0.element.title)\($0.offset)", step: $0.element) }
        VStack(alignment: .leading, spacing: 10) {
            heading {
                Text(group.title).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                Text(group.note).obiType(.caption).foregroundStyle(ObiInk.muted).monospacedDigit()
                    .contentTransition(.numericText())
            }
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    step(row.step, last: row.id == rows.last?.id).entryTransition()
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .obiPanel(fill: ObiInk.track)
        .ledgerAnimation(value: group)
    }

    /// 标题与右侧金额，大字号改竖排。
    private func heading(@ViewBuilder content: () -> some View) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout { content() }
    }

    @ViewBuilder private func step(_ step: CopyHistoryStep, last: Bool) -> some View {
        let row = CopyHistoryRow(step: step, now: step == current, last: last)
        switch step.undone ? nil : step.source {
        case .shipment(let id):
            NavigationLink(value: LedgerRoute.shipment(id)) { row }.buttonStyle(.plain).accessibilityHint("查看运输批次")
        case .sale(let id):
            NavigationLink { RollbackSaleView(id: id, ledger: ledger, covers: covers) } label: { row }
                .buttonStyle(.plain).accessibilityHint("查看售出单")
        case nil: row
        }
    }
}

/// 实心点是现在这一步，虚线点是接下来的，删除线是已撤销的。
private struct CopyHistoryRow: View {
    let step: CopyHistoryStep
    let now: Bool
    let last: Bool
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 28
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let quiet = step.next || step.undone
        let line = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        HStack(alignment: .top, spacing: 10) {
            dot
            VStack(alignment: .leading, spacing: 2) {
                line {
                    HStack(spacing: 8) {
                        Text(step.title).strikethrough(step.undone).fontWeight(quiet ? .medium : .semibold)
                            .foregroundStyle(quiet ? ObiInk.muted : ObiInk.text).fixedSize(horizontal: false, vertical: true)
                        if step.undone { Text("已撤销").obiType(.caption).foregroundStyle(ObiInk.muted).fixedSize() }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 4) {
                        Text(step.date.isEmpty ? step.next ? "" : "日期待补" : LedgerDate.day(step.date))
                            .contentTransition(.numericText())
                        if !step.undone, step.source != nil { Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true) }
                    }
                    .obiType(.caption).foregroundStyle(ObiInk.muted).fixedSize()
                }
                .obiType(.body).frame(minHeight: side)
                if !step.details.isEmpty {
                    // 每项内部不断开，只在两项之间换行。
                    TagLines(gap: 4) {
                        ForEach(step.details.indices, id: \.self) { index in
                            Text((index > 0 ? "· " : "") + step.details[index])
                        }
                    }
                    .obiType(.caption).foregroundStyle(ObiInk.muted)
                }
            }
            .monospacedDigit()
        }
        .padding(.bottom, last ? 2 : 14)
        .background(alignment: .topLeading) {
            if !last {
                CopyHistoryLine().stroke(ObiInk.strongLine, style: StrokeStyle(lineWidth: 2, dash: step.next ? [4, 4] : []))
                    .frame(width: 2).padding(.top, side).padding(.leading, side / 2 - 1).entryTransition()
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(now ? .isSelected : [])
    }

    private var dot: some View {
        ObiIcon(icon, 15).foregroundStyle(now ? ObiInk.panel : ObiInk.muted)
            .frame(width: side, height: side)
            .background(now ? ObiInk.text : step.next || step.undone ? .clear : ObiInk.panel, in: .circle)
            .overlay {
                Circle().strokeBorder(now ? ObiInk.text : ObiInk.strongLine,
                                      style: StrokeStyle(lineWidth: 1.5, dash: step.next || step.undone ? [3, 3] : []))
            }
            .ledgerAnimation(value: now)
            .accessibilityHidden(true)
    }

    private var icon: ObiGlyph {
        switch step.kind {
        case .buy: .web(.moduleReceipt)
        case .send: .web(.modulePlane)
        case .arrive, .move: .web(.box)
        case .trash: "trash"
        case .sold: .web(.moduleTag)
        case .ship: .web(.moduleTruck)
        case .received, .wait: "checkmark"
        case .back: .web(.refund)
        case .refund: "arrow.uturn.backward"
        }
    }
}

private struct CopyHistoryLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { $0.move(to: CGPoint(x: rect.midX, y: 0)); $0.addLine(to: CGPoint(x: rect.midX, y: rect.maxY)) }
    }
}
