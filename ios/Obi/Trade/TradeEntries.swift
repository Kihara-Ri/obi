// 把同一售出表单接到副本详情和合单入口，对照 web/src/{forms/DetailDrawer,forms/detail/ManagePage,pages/BulkBar}.tsx。
import ObiCore
import ObiSync
import ObiTrade
import SwiftUI

struct TradeContext: Sendable, Equatable {
    let ledger: LedgerModel
    let covers: CoverLoader?
    let openPending: @MainActor () -> Void

    /// 随环境值传给所有页面。闭包无法比较，不自己定义相等，外层每刷新一次全部列表都会跟着重排。
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.ledger === rhs.ledger && lhs.covers === rhs.covers }
}

extension EnvironmentValues {
    @Entry var tradeContext: TradeContext?
}

public struct BundleSaleButton: View {
    let recordIDs: [String]
    let onQueued: @MainActor () -> Void
    @Environment(\.tradeContext) private var context

    /// `onQueued` 在售出进入写入队列后调用，批量栏用它退出选择模式（与流转动作一致）。
    public init(recordIDs: [String], onQueued: @escaping @MainActor () -> Void = {}) {
        self.recordIDs = recordIDs
        self.onQueued = onQueued
    }

    public var body: some View {
        if let context, LedgerModules(context.ledger.snapshot).trading {
            SaleEntryButton(ids: recordIDs, fromBulkBar: true, context: context, onQueued: onQueued)
                .entryTransition()
        }
    }
}

struct RecordTradeSection: View {
    let record: Record
    @Environment(\.tradeContext) private var context

    var body: some View {
        if let context {
            tradeSection(context)
                .ledgerAnimation(value: LedgerModules(context.ledger.snapshot))
                .ledgerAnimation(value: context.ledger.snapshot.sales)
                .ledgerAnimation(value: TradeQueuePresentation(context.ledger.pending))
        }
    }

    @ViewBuilder private func tradeSection(_ context: TradeContext) -> some View {
        let ledger = context.ledger
        let snapshot = ledger.snapshot
        let queue = TradeQueuePresentation(ledger.pending)
        if LedgerModules(snapshot).trading, let id = record.id {
            let history = TradeLedger.copyHistory(id, in: snapshot)
            let queued = queue.entry(forCopy: id)
            if !history.isEmpty || queued != nil {
                ObiSection("交易历史") {
                    if let queued {
                        TradeQueueRow(entry: queued, showSummary: false, openPending: context.openPending)
                            .padding(.vertical, 9).entryTransition()
                    }
                    ForEach(history, id: \.sale.id) { trade in
                        let entry = queue.entry(forSale: trade.sale.id)
                        ObiFieldRows(fields: [
                            (trade.sale.date.map { "\($0) 售出" } ?? "售出", trade.statusLabel ?? "—"),
                            ("到手", entry == nil ? TradePresentation.amount(trade.net?.decimal) : nil),
                            ("利润", entry == nil ? trade.profit?.formatted(as: .cny) : nil),
                            ("地址", trade.address),
                        ]).entryTransition()
                        if let entry {
                            TradeQueueRow(entry: entry, showSummary: false, openPending: context.openPending)
                                .padding(.vertical, 9).entryTransition()
                        }
                    }
                }.entryTransition()
            }
        }
    }
}

struct SaleEntryButton: View {
    let ids: [String]
    let fromBulkBar: Bool
    let context: TradeContext
    var onQueued: @MainActor () -> Void = {}
    @AppStorage("saleChannel") private var lastChannel = "闲鱼"
    @State private var selection: Selection?

    private struct Selection: Identifiable {
        let id = UUID()
        let records: [Record]
    }

    var body: some View {
        let snapshot = context.ledger.snapshot
        let queue = TradeQueuePresentation(context.ledger.pending)
        let records = TradeLedger.saleRecords(ids, in: snapshot, fromBulkBar: fromBulkBar)
        let canSell = records != nil && ids.allSatisfy { queue.entry(forCopy: $0) == nil }
        Button(TradePresentation.formTitle(bundle: fromBulkBar)) {
            if let records { selection = Selection(records: records) }
        }
        .disabled(!canSell)
        .ledgerAnimation(value: canSell)
        .sheet(item: $selection) { selection in
            SaleSheet(records: selection.records, ledger: context.ledger, lastChannel: lastChannel,
                      fromBulkBar: fromBulkBar, onQueued: onQueued)
        }
    }
}
