// 从流转记录和「不能回滚」的列表进入的售出单，与售出中页共用销售单卡片，对照 web/src/pages/SaleDrawer.tsx。
import ObiCore
import ObiSync
import ObiTrade
import SwiftUI

struct RollbackSaleView: View {
    let id: String
    let ledger: LedgerModel
    let covers: CoverLoader?
    @State private var pendingShown = false

    var body: some View {
        let sale = ledger.tables.sales.lazy.map(Sale.init).first { $0.id == id }
        let enabled = LedgerModules(modules: ledger.tables.modules).trading
        let queue = TradeQueuePresentation(ledger.pending)
        let context = TradeContext(ledger: ledger, covers: covers) { pendingShown = true }
        ObiDetailPage(title: "售出单") {
            if enabled, let sale {
                SaleCard(card: TradeLedger.card(for: sale, in: ledger.snapshot, today: TradeRules.today()),
                         queueEntry: queue.entry(forSale: id), context: context)
                    .environment(\.tradeContext, context)
                    .entryTransition()
            } else {
                Text("这笔交易已不存在。").obiType(.control).foregroundStyle(ObiInk.muted).entryTransition()
            }
        }
        .ledgerAnimation(value: sale)
        .ledgerAnimation(value: queue)
        .ledgerAnimation(value: enabled)
        .sheet(isPresented: $pendingShown) { NavigationStack { PendingOperationsView(model: ledger) } }
    }
}
