// 使用系统标签栏浏览同一本账，交易入口对照 web/src/pages/{ShippingPage,TradesPage}.tsx。
import ObiSync
import ObiTrade
import SwiftUI

struct LedgerReauthorization: Sendable {
    let perform: @MainActor () async -> Void
}

extension EnvironmentValues {
    @Entry var ledgerReauthorization: LedgerReauthorization?
}

struct LedgerTabs: View {
    private enum Selection: Hashable { case stock, transit, trade, more, lookup }

    let model: LedgerModel
    let covers: CoverLoader?
    let reauthorize: () async -> Void
    let signOut: () async -> Void

    @State private var selection: Selection = .stock
    @State private var morePath = NavigationPath()

    private enum MoreDestination: Hashable { case reserve, statistics, settings, pending }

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
            Tab("更多", systemImage: "ellipsis.circle", value: .more) {
                NavigationStack(path: $morePath) {
                    List {
                        if trading {
                            NavigationLink(value: MoreDestination.reserve) {
                                Label("找专辑", systemImage: "music.note.list")
                            }.entryTransition()
                        }
                        NavigationLink(value: MoreDestination.statistics) {
                            Label("统计", systemImage: "chart.bar.xaxis")
                        }
                        NavigationLink(value: MoreDestination.settings) {
                            Label("设置", systemImage: "gearshape")
                        }
                    }
                    .navigationTitle("更多")
                    .ledgerAnimation(value: trading)
                    .navigationDestination(for: MoreDestination.self) { destination in
                        switch destination {
                        case .reserve:
                            ReserveRootView(model: model, covers: covers, reauthorize: reauthorize)
                                .onChange(of: trading, initial: true) { _, enabled in
                                    if !enabled { morePath = NavigationPath() }
                                }
                        case .statistics: StatisticsView(model: model)
                        case .settings: SettingsView(model: model, signOut: signOut)
                        case .pending: PendingOperationsView(model: model)
                        }
                    }
                }
            }
            Tab("查询", systemImage: "magnifyingglass", value: .lookup, role: .search) {
                NavigationStack {
                    LookupRootView(model: model, covers: covers)
                        .copyDetails(model: model, covers: covers)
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
        .environment(\.ledgerReauthorization, LedgerReauthorization { await reauthorize() })
        .sensoryFeedback(.error, trigger: rejected) { old, new in !new.subtracting(old).isEmpty }
        .ledgerAnimation(value: circulation)
        .ledgerAnimation(value: trading)
        .ledgerAnimation(value: orderCount)
    }

    private func openPending() {
        morePath = NavigationPath([MoreDestination.pending])
        selection = .more
    }
}
