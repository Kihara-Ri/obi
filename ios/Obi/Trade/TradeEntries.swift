// 把同一售出表单接到副本详情和合单入口，对照 web/src/{forms/DetailDrawer,forms/detail/ManagePage,pages/BulkBar}.tsx。
import ObiCore
import ObiReserve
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

struct RecordTradeSection: View {
    let record: Record
    @Environment(\.tradeContext) private var context

    var body: some View {
        if let context {
            tradeSection(context)
                .ledgerAnimation(value: LedgerModules(context.ledger.snapshot))
                .ledgerAnimation(value: context.ledger.tables.sales)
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
                ObiSection("交易历史", icon: .web(.moduleList)) {
                    if let queued {
                        TradeQueueRow(entry: queued, showSummary: false, openPending: context.openPending)
                            .padding(.vertical, 9).entryTransition()
                    }
                    ForEach(history, id: \.sale.id) { trade in
                        let entry = queue.entry(forSale: trade.sale.id)
                        ObiFieldRows(fields: [
                            (trade.sale.date.map { "\(LedgerDate.day($0))售出" } ?? "售出", trade.statusLabel ?? "—"),
                            ("到手", entry == nil ? TradePresentation.amount(trade.net?.decimal) : nil),
                            ("地址", trade.address),
                        ], notes: entry == nil ? trade.profit.map { ["到手": "利润 " + $0.formatted(as: .cny)] } ?? [:] : [:])
                        .entryTransition()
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
    let id: String
    let context: TradeContext
    @AppStorage("saleChannel") private var lastChannel = "闲鱼"
    @State private var selection: StockSale?

    var body: some View {
        let ledger = context.ledger
        let sale = StockSale(ids: [id], model: ledger)
        let title = StockSale.title(reserved: ReserveLedger(ledger.snapshot).holds[id] != nil)
        Button(title) { selection = sale }
            .contentTransition(.opacity)
            .disabled(sale == nil)
            .ledgerAnimation(value: sale == nil)
            .ledgerAnimation(value: title)
            .sheet(item: $selection) { sale in
                SaleSheet(records: sale.records, ledger: ledger, lastChannel: lastChannel,
                          fromBulkBar: false, delivery: sale.delivery)
            }
    }
}
