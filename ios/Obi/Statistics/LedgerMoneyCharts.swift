// 对照 pages/LedgerChart 和 LedgerTable。图形只做显示，表格使用服务器派生金额。
import SwiftUI

struct LedgerMoneyCharts: View {
    let months: [LedgerMonth]
    let modules: LedgerModules
    private var buy: Bool { modules.acquisition }
    private var sell: Bool { modules.trading }
    private var profit: Bool { buy && sell }
    @ScaledMetric(relativeTo: .body) private var column: CGFloat = 47
    private var peak: Decimal {
        months.reduce(Decimal(1)) { max($0, buy ? $1.buy : 0, sell ? $1.net : 0) }
    }

    var body: some View {
        VStack(spacing: 12) {
            chart
            ViewThatFits(in: .horizontal) {
                table
                ScrollView(.horizontal) { table.fixedSize(horizontal: true, vertical: false) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12).obiPanel(14)
        }
        .foregroundStyle(ObiInk.text).monospacedDigit()
        .ledgerAnimation(value: months).ledgerAnimation(value: modules)
    }

    private var chart: some View {
        let top = peak
        return VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(Array(months.enumerated()), id: \.element.id) { i, m in
                        let year = m.id.prefix(4)
                        VStack(spacing: 4) {
                            if profit && m.hasRealizedSales {
                                Text(Self.short(m.profit)).obiType(.tag, .semibold)
                                    .foregroundStyle(tone(m.profit, zero: ObiInk.muted))
                                    .contentTransition(.numericText()).entryTransition()
                            }
                            HStack(alignment: .bottom, spacing: 3) {
                                if buy { bar(m.buy, top, ObiInk.strongLine) }
                                if sell { bar(m.net, top, ObiInk.yellow) }
                            }
                            .frame(maxWidth: .infinity, minHeight: 100, alignment: .bottom)
                            .overlay(alignment: .bottom) { ObiInk.line.frame(height: 1) }
                            Text("\(Int(m.id.suffix(2)) ?? 0)月").obiType(.detail)
                            Text(year).obiType(.tag).foregroundStyle(ObiInk.faint)
                                .opacity(i == 0 || months[i - 1].id.prefix(4) != year ? 1 : 0)
                        }
                        .frame(width: column)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(monthTitle(m))
                        .accessibilityValue(values(m).joined(separator: "，"))
                    }
                }
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.trailing)
            .defaultScrollAnchor(.center, for: .alignment)
            TagLines(gap: 14) {
                if buy { key("买入支出", ObiInk.strongLine) }
                if sell { key("售出到手", ObiInk.yellow) }
                if profit { Text("柱顶数字：当月利润") }
            }.obiType(.metadata)
        }.foregroundStyle(ObiInk.muted).padding(16).obiPanel(14)
    }

    private func key(_ label: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(label)
        }
    }

    private func bar(_ amount: Decimal, _ top: Decimal, _ color: Color) -> some View {
        let fraction = CGFloat(NSDecimalNumber(decimal: amount / top).doubleValue)
        return UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
            .fill(color).frame(width: 12, height: amount > 0 ? max(2, (fraction * 100).rounded()) : 0)
    }

    static func short(_ amount: Decimal) -> String {
        let rounded = abs(floor(NSDecimalNumber(decimal: amount).doubleValue + 0.5))
        let text = rounded >= 10000 ? String(format: "%.1f万", rounded / 10000) : String(format: "%.0f", rounded)
        return (amount > 0 ? "+" : amount < 0 ? "−" : "") + text
    }

    private func tone(_ amount: Decimal, zero: Color = ObiInk.text) -> Color {
        amount > 0 ? ObiInk.green : amount < 0 ? ObiInk.red : zero
    }

    private func monthTitle(_ month: LedgerMonth) -> String {
        "\(month.id.prefix(4))年\(Int(month.id.suffix(2)) ?? 0)月"
    }

    private func values(_ m: LedgerMonth) -> [String] {
        [buy && m.buyCount > 0 ? "买入 " + formatAmount(m.buy) : nil,
         sell && m.sold > 0 ? "到手 " + formatAmount(m.net) : nil,
         profit && m.hasRealizedSales ? "利润 " + signedAmount(m.profit) : nil].compactMap { $0 }
    }

    private func details(_ m: LedgerMonth) -> String {
        [sell && m.sold > 0 ? "卖 \(m.sold)" : nil, buy && m.buyCount > 0 ? "买 \(m.buyCount)" : nil,
         sell && m.returned > 0 ? "退货 \(m.returned)" : nil,
         buy && m.buyUnknown > 0 ? "\(m.buyUnknown) 张成本待补" : nil,
         profit && m.unknownCost > 0 ? "\(m.unknownCost) 张未计利润" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    private var table: some View {
        Grid(alignment: .topTrailing, horizontalSpacing: 8, verticalSpacing: 12) {
            GridRow {
                Text("月份").frame(maxWidth: .infinity, alignment: .leading)
                if buy { Text("买入") }
                if sell { Text("到手") }
                if profit { Text("利润") }
            }.obiType(.metadata, .medium).foregroundStyle(ObiInk.muted)
            ForEach(months.reversed()) { m in
                if m.id != months.last?.id { Divider().gridCellUnsizedAxes(.horizontal) }
                GridRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(monthTitle(m)).fontWeight(.semibold)
                        let note = details(m)
                        if !note.isEmpty {
                            Text(note).obiType(.detail).foregroundStyle(ObiInk.faint)
                            .lineSpacing(3).frame(width: 114, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if buy { Text(m.buyCount > 0 ? formatAmount(m.buy) : "—").fixedSize() }
                    if sell { Text(m.sold > 0 ? formatAmount(m.net) : "—").fixedSize() }
                    if profit {
                        Text(m.hasRealizedSales ? signedAmount(m.profit) : "—").fixedSize().foregroundStyle(tone(m.profit))
                    }
                }.obiType(.filter).accessibilityElement(children: .combine)
            }
            if months.count > 1 {
                ObiInk.text.frame(height: 1.5).gridCellUnsizedAxes(.horizontal)
                GridRow {
                    Text("合计").frame(maxWidth: .infinity, alignment: .leading)
                    if buy { Text(formatAmount(months.reduce(0) { $0 + $1.buy })).fixedSize() }
                    if sell { Text(formatAmount(months.reduce(0) { $0 + $1.net })).fixedSize() }
                    if profit {
                        let total = months.reduce(Decimal.zero) { $0 + $1.profit }
                        Text(signedAmount(total)).fixedSize().foregroundStyle(tone(total))
                    }
                }.obiType(.caption, .bold)
            }
        }
    }
}

func signedAmount(_ amount: Decimal) -> String {
    (amount > 0 ? "+" : amount < 0 ? "−" : "") + formatAmount(abs(amount))
}
