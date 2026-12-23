// 对照网页账本的统计卡、按月收支图和明细表。
import ObiFlow
import ObiCore
import ObiSync
import SwiftUI

struct StatisticsView: View {
    let model: LedgerModel

    var body: some View {
        let snapshot = model.snapshot
        let modules = LedgerModules(snapshot)
        let records = snapshot.records.map(Record.init)
        let months = LedgerStatistics.months(records: records, sales: snapshot.sales.map(Sale.init))
        ObiList {
            if modules.trading {
                LedgerHero(months: months, acquisition: modules.acquisition, sales: snapshot.sales.map(Sale.init))
                    .shelfInset(12).entryTransition()
            }
            LedgerStock(records: records.filter(\.collected), modules: modules,
                        shipments: ShipmentReadModel(snapshot: snapshot)).shelfInset(12)
            if modules.acquisition || modules.trading {
                if months.isEmpty {
                    Text("还没有买入或售出记录。").obiType(.control).foregroundStyle(ObiInk.muted).shelfInset()
                } else {
                    Text("每月收支").obiType(.row, .bold).foregroundStyle(ObiInk.text)
                        .padding(.top, 12).shelfInset(12)
                    LedgerMoneyCharts(months: months, modules: modules).shelfInset(24)
                }
            }
        }
        .listStyle(.plain).navigationTitle("账本")
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: records)
        .ledgerAnimation(value: months)
        .ledgerAnimation(value: modules)
    }
}
