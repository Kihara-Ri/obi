// 条目表单里的价格与利润两组行，对照 web/src/forms/ReserveProfitRows.tsx。
// 价格留空按全款。交付后只显示销售单上的实际数。
import ObiCore
import ObiReserve
import SwiftUI

struct ReserveProfitSections<Header: View>: View {
    let item: ReserveItem
    let record: Record?
    let sales: [JSONValue]
    let showsProfit: Bool
    @Binding var value: ReserveAlbumInput
    @ViewBuilder let header: () -> Header

    var body: some View {
        Section {
            ReserveDepositRow(title: "价格", prompt: "留空按全款", value: $value.price).disabled(item.isLocked)
            ReserveDepositRow(title: item.isLocked ? "定金　已抵扣" : "定金", value: $value.deposit).disabled(item.isLocked)
            if !item.isLocked, let rest { line("尾款", ReserveMoneyText.short(rest)).entryTransition() }
        } header: { header() }
        if showsProfit {
            Section {
                if !item.isLocked {
                    line("买入成本", costText)
                    ReserveDepositRow(title: "寄出运费（预估）", prompt: "选填", value: $value.postage)
                    ReserveDepositRow(title: "包装费（预估）", prompt: "选填", value: $value.packing)
                }
                line("毛利润", gain?.line ?? (item.isLocked || record?.cost != nil ? "未定价" : "成本待定"),
                     tone: gain.map { $0.profit < 0 ? ObiInk.red : ObiInk.green } ?? ObiInk.muted)
            }
        }
    }

    private func amount(_ text: String) -> Decimal? { Money(text.trimmingCharacters(in: .whitespaces))?.decimal }

    private var rest: Decimal? {
        guard let price = amount(value.price) else { return nil }
        let rest = price - (amount(value.deposit) ?? 0)
        return rest >= 0 ? rest : nil
    }

    private var gain: ReserveProfit? {
        if item.isLocked { return ReserveProfit(item, record: record, sales: sales) }
        let paid = amount(value.deposit)
        return ReserveProfit(price: amount(value.price) ?? paid.flatMap { $0 > 0 ? $0 : nil },
                             cost: record?.cost?.decimal, postage: amount(value.postage), packing: amount(value.packing))
    }

    private var costText: String {
        guard let record else { return "入库后带入" }
        if let cost = record.cost { return cost.formatted(as: .cny) }
        return record.buyCost == nil ? "成本待补" : "运费待折算"
    }

    private func line(_ title: String, _ text: String, tone: Color = ObiInk.text) -> some View {
        LabeledContent(title) {
            Text(text).monospacedDigit().foregroundStyle(tone).contentTransition(.opacity)
        }
    }
}
