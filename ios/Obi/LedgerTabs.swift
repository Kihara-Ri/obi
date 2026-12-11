// 使用系统标签栏和独立的导航栈浏览同一本账，集中显示同步状态。
import ObiSync
import SwiftUI

struct LedgerTabs: View {
    private enum Selection: Hashable { case stock, transit, statistics, settings }

    let model: LedgerModel
    let covers: CoverLoader?
    let reauthorize: () async -> Void
    let signOut: () async -> Void

    @State private var selection: Selection = .stock

    var body: some View {
        let circulation = LedgerModules(model.snapshot).circulation
        TabView(selection: Binding(
            get: { !circulation && selection == .transit ? .stock : selection },
            set: { selection = $0 }
        )) {
            Tab("库存", systemImage: "opticaldisc", value: .stock) {
                NavigationStack { InventoryView(model: model, covers: covers) }
            }
            if circulation {
                Tab("在途", systemImage: "airplane", value: .transit) {
                    NavigationStack { TransitView(model: model, covers: covers) }
                }
            }
            Tab("统计", systemImage: "chart.bar.xaxis", value: .statistics) {
                NavigationStack { StatisticsView(model: model) }
            }
            Tab("设置", systemImage: "gearshape", value: .settings) {
                NavigationStack { SettingsView(model: model, signOut: signOut) }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SyncStatusBar(model: model, reauthorize: reauthorize)
        }
        .onChange(of: circulation) { _, enabled in
            if !enabled && selection == .transit { selection = .stock }
        }
        .ledgerAnimation(value: circulation)
        .ledgerAnimation(value: model.phase)
        .ledgerAnimation(value: model.pending.count)
        .ledgerAnimation(value: model.lastSynced)
    }
}
