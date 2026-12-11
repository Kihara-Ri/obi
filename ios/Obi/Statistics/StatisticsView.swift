// 用 Swift Charts 展示网页账本中可从离线副本精确汇总的分段及月份。
import Charts
import ObiCore
import ObiSync
import SwiftUI

struct StatisticsView: View {
    let model: LedgerModel

    var body: some View {
        let snapshot = model.snapshot
        let modules = LedgerModules(snapshot)
        let stock = LedgerStatistics.stock(records: snapshot.records, circulation: modules.circulation)
        let months = LedgerStatistics.months(records: snapshot.records.map(Record.init), sales: snapshot.sales.map(Sale.init))
        List {
            stocking(stock)
            if modules.acquisition || modules.trading {
                Section("每月收支") {
                    if months.isEmpty {
                        ContentUnavailableView("还没有买入或售出记录", systemImage: "chart.bar")
                    } else {
                        LedgerMoneyCharts(months: months, modules: modules)
                    }
                }
            }
        }
        .navigationTitle("统计")
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: stock)
        .ledgerAnimation(value: months)
        .ledgerAnimation(value: modules)
    }

    private func stocking(_ stock: [StockCount]) -> some View {
        let total = stock.reduce(0) { $0 + $1.count }
        return Section("库存") {
            LabeledContent("合计", value: "\(total) 张")
                .contentTransition(.numericText())
            if total > 0 {
                Chart(stock) { bucket in
                    BarMark(x: .value("张数", bucket.count), y: .value("分段", bucket.id))
                        .foregroundStyle(.primary)
                        .accessibilityLabel(bucket.id)
                        .accessibilityValue("\(bucket.count) 张")
                }
                .chartYScale(domain: stock.map(\.id))
                .chartYAxis {
                    AxisMarks(preset: .aligned, position: .leading, values: stock.map(\.id)) { value in
                        AxisValueLabel {
                            if let name = value.as(String.self) { Text(name) }
                        }
                    }
                }
                .frame(minHeight: CGFloat(stock.count) * 44)
                .accessibilityLabel("库存张数")
            }
            ForEach(stock) { bucket in
                LabeledContent(bucket.id, value: "\(bucket.count) 张")
                    .contentTransition(.numericText())
            }
        }
    }
}
