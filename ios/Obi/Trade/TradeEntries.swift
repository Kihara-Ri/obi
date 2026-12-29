// 把同一售出表单接到副本详情和合单入口，对照 web/src/{forms/DetailDrawer,pages/BulkBar}.tsx。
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
