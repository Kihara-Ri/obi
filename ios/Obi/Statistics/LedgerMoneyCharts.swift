// 以整数分绘制可横向浏览的金额图，并为读屏和逐月核对保留准确金额。
import Charts
import SwiftUI

struct LedgerMoneyCharts: View {
    let months: [LedgerMonth]
    let modules: LedgerModules

    @ScaledMetric(relativeTo: .body) private var chartHeight = 156

    var body: some View {
        let profit = months.filter(\.hasRealizedSales)
        let flows = months.flatMap { month in
            [modules.acquisition ? Plot(month: month.id, name: "买入支出", amount: month.buy) : nil,
             modules.trading ? Plot(month: month.id, name: "售出到手", amount: month.net) : nil].compactMap { $0 }
        }
        moneyChart(flows, domain: months.map(\.id), title: "每月收支", grouped: true)
        if modules.acquisition && modules.trading && !profit.isEmpty {
            moneyChart(profit.compactMap { Plot(month: $0.id, name: "当月利润", amount: $0.profit) },
                       domain: months.map(\.id), title: "当月利润", grouped: false)
            let unknown = profit.reduce(0) { $0 + $1.unknownCost }
            if unknown > 0 {
                Text("\(unknown) 张成本待补，未计入利润")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        DisclosureGroup("月度明细") {
            ForEach(months.reversed()) { month in
                VStack(alignment: .leading) {
                    Text(month.id).font(.headline)
                    if modules.acquisition {
                        moneyRow("买入支出", month.buyCount > 0 ? month.buy : nil)
                        if month.buyUnknown > 0 {
                            Text("\(month.buyUnknown) 张成本待补")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if modules.trading { moneyRow("售出到手", month.sold > 0 ? month.net : nil) }
                    if modules.acquisition && modules.trading {
                        moneyRow("当月利润", month.hasRealizedSales ? month.profit : nil)
                    }
                }
            }
        }
    }

    private struct Plot: Identifiable {
        let month: String
        let name: String
        let cents: Int
        var id: String { month + name }

        init?(month: String, name: String, amount: Decimal) {
            guard let cents = chartCents(amount) else { return nil }
            self.month = month
            self.name = name
            self.cents = cents
        }
    }

    private func moneyRow(_ label: String, _ amount: Decimal?) -> some View {
        LabeledContent(label, value: amount.map { formatAmount($0) } ?? "—")
            .contentTransition(.numericText())
    }

    private func moneyChart(_ data: [Plot], domain: [String], title: String, grouped: Bool) -> some View {
        let visible = min(domain.count, 6)
        let colors: [Color] = grouped && modules.acquisition && modules.trading ? [.secondary, .primary] : [.primary]
        return VStack(alignment: .leading) {
            if !grouped { Text(title).font(.headline) }
            Chart(data) { point in
                BarMark(x: .value("月份", point.month), y: .value(point.name, point.cents))
                    .position(by: .value("项目", point.name))
                    .foregroundStyle(by: .value("项目", point.name))
                    .accessibilityLabel("\(point.month) \(point.name)")
                    .accessibilityValue(formatAmount(Decimal(point.cents) / 100))
            }
            .chartForegroundStyleScale(range: colors)
            .chartLegend(grouped ? .visible : .hidden)
            .chartXScale(domain: domain)
            .chartScrollableAxes(.horizontal)
            .chartXVisibleDomain(length: visible)
            .chartScrollPosition(initialX: domain[domain.count - visible])
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let cents = value.as(Int.self) {
                            Text(formatAmount(Decimal(cents) / 100))
                        }
                    }
                }
            }
            .frame(height: chartHeight)
            .accessibilityLabel(title)
        }
    }
}
