// 导出清单的「算价示例」，对照 web/src/forms/ExportPriceChain.tsx 与 core/price-list.ts 的 priceExample（2026-12-26 用户：
// 导出设置想直观，但开关、円 / 元分段和一段公式说明堆在一起显得乱）。拿成本居中的一张，把
// 「成本 →（+人工）→ 对外成本 →（+利润）→ 售价」画成一条链，改比例、固定费、利润时数字当场滚动变化，取代原来的公式文字。
// 只开「对外成本」时链到对外成本为止，后两格收起、前面的格子顺势变宽。
import ObiCore
import SwiftUI

struct PriceExample: Equatable {
    let title: String
    let own: Decimal
    let labor: Decimal
    let shown: Decimal
    let profit: Decimal
    let price: Decimal

    /// 成本已知的副本里，按成本排序取中间那张（偶数张取偏小的一张），同网页。
    init?(_ records: [Record], rate: Decimal, fee: Decimal, profit: Decimal) {
        let priced: [(Record, Decimal)] = records.compactMap { row in
            guard let cost = row.cost?.decimal else { return nil }
            return (row, cost)
        }
        let known = priced.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            return (lhs.0.title ?? "") < (rhs.0.title ?? "")
        }
        guard !known.isEmpty else { return nil }
        let (row, own) = known[(known.count - 1) / 2]
        let auto = ListPrice(cost: own, ask: nil, rate: rate, fee: fee, profit: profit)
        guard let shown = auto.shown, let price = auto.price else { return nil }
        title = row.title ?? ""
        self.own = own
        labor = max(0, shown - own)
        self.shown = shown
        self.profit = price - shown
        self.price = price
    }
}

struct ExportPriceChain: View {
    let example: PriceExample?
    let showPrice: Bool
    let missing: String

    var body: some View {
        if let example {
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    step("成本", example.own)
                    op("人工", example.labor)
                    step("对外成本", example.shown, final: !showPrice)
                    if showPrice {
                        op("利润", example.profit).entryTransition()
                        step("售价", example.price, final: true).entryTransition()
                    }
                }
                .accessibilityElement(children: .combine).accessibilityLabel("算价示例")
                Text("以「\(example.title)」为例 · 都进到整元，缺成本的写「\(missing)」")
                    .obiType(.caption).foregroundStyle(ObiInk.muted).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 6)
            .ledgerAnimation(value: showPrice)
        } else {
            Text("清单里还没有已知成本的专辑，价格会写「\(missing)」").obiType(.caption).foregroundStyle(ObiInk.muted)
        }
    }

    private func step(_ label: String, _ value: Decimal, final: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(label).obiType(.detail).lineLimit(1)
                .foregroundStyle(final ? ObiInk.black : ObiInk.muted)
            Text(money(value)).obiType(.row, .semibold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(final ? ObiInk.black : ObiInk.text)
                .contentTransition(.numericText(value: NSDecimalNumber(decimal: value).doubleValue))
        }
        .padding(.vertical, 7).padding(.horizontal, 4).frame(maxWidth: .infinity)
        .background(final ? ObiInk.yellow : ObiInk.track, in: .rect(cornerRadius: 10))
        .ledgerAnimation(value: value)
    }

    private func op(_ label: String, _ value: Decimal) -> some View {
        VStack(spacing: 1) {
            Text("+" + label).obiType(.detail).foregroundStyle(ObiInk.muted)
            Text(money(value)).obiType(.detail, .semibold).monospacedDigit().foregroundStyle(ObiInk.text)
                .contentTransition(.numericText(value: NSDecimalNumber(decimal: value).doubleValue))
        }
        .lineLimit(1).fixedSize().frame(minWidth: 40)
        .ledgerAnimation(value: value)
    }

    private func money(_ value: Decimal) -> String { "¥\(value)" }
}
