// 使用系统标签栏浏览同一本账，交易入口对照 web/src/pages/{ShippingPage,TradesPage}.tsx。
import ObiSync
import ObiTrade
import SwiftUI

struct LedgerTabs: View {
    private enum Selection: Hashable { case stock, transit, trade, statistics, settings }

    let model: LedgerModel
    let covers: CoverLoader?
    let reauthorize: () async -> Void
    let signOut: () async -> Void

    @State private var selection: Selection = .stock
    @State private var settingsPath: [SettingsDestination] = []

    private enum SettingsDestination: Hashable { case pending }

    var body: some View {
        let modules = LedgerModules(model.snapshot)
        let circulation = modules.circulation
        let trading = modules.trading
        let tradeContext = TradeContext(ledger: model, covers: covers, openPending: openPending)
        let orderCount = trading ? TradeLedger.shippingSummary(model.snapshot, today: TradeRules.today()).orderCount : 0
        let rejected = Set(TradeQueuePresentation(model.pending).entries.filter(\.needsAttention).map(\.id))
        TabView(selection: Binding(
            get: { (!circulation && selection == .transit) || (!trading && selection == .trade) ? .stock : selection },
            set: { selection = $0 }
        )) {
            Tab("库存", systemImage: "opticaldisc", value: .stock) {
                NavigationStack {
                    InventoryView(model: model, covers: covers,
                                  reauthorize: reauthorize, showPending: openPending)
                }
            }
            if circulation {
                Tab("在途", systemImage: "airplane", value: .transit) {
                    NavigationStack { TransitView(model: model, covers: covers) }
                }
            }
            if trading {
                Tab("交易", systemImage: "arrow.left.arrow.right", value: .trade) {
                    NavigationStack { TradePage(context: tradeContext, openStock: { selection = .stock }) }
                }
                .badge(orderCount)
            }
            Tab("统计", systemImage: "chart.bar.xaxis", value: .statistics) {
                NavigationStack { StatisticsView(model: model) }
            }
            Tab("设置", systemImage: "gearshape", value: .settings) {
                NavigationStack(path: $settingsPath) {
                    SettingsView(model: model, signOut: signOut)
                        .navigationDestination(for: SettingsDestination.self) { _ in
                            PendingOperationsView(model: model)
                        }
                }
            }
        }
        .tabViewBottomAccessory {
            SyncStatusBar(model: model, reauthorize: reauthorize)
        }
        .onChange(of: circulation) { _, enabled in
            if !enabled && selection == .transit { selection = .stock }
        }
        .onChange(of: trading) { _, enabled in
            if !enabled && selection == .trade { selection = .stock }
        }
        .environment(\.tradeContext, tradeContext)
        .sensoryFeedback(.error, trigger: rejected) { old, new in !new.subtracting(old).isEmpty }
        .ledgerAnimation(value: circulation)
        .ledgerAnimation(value: trading)
        .ledgerAnimation(value: orderCount)
    }

    private func openPending() {
        settingsPath = [.pending]
        selection = .settings
    }
}
