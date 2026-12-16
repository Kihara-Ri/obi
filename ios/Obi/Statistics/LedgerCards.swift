// StatsPage.tsx 顶部两张卡，只汇总已同步金额；未补成本不进利润率。
import ObiCore
import ObiFlow
import SwiftUI

struct LedgerHero: View {
    let months: [LedgerMonth]
    let acquisition: Bool
    let sales: [Sale]

    var body: some View {
        let profit = months.reduce(Decimal.zero) { $0 + $1.profit }
        let net = months.reduce(Decimal.zero) { $0 + $1.net }
        let loss = months.reduce(Decimal.zero) { $0 + $1.loss }
        let known = months.reduce(Decimal.zero) { $0 + $1.knownNet }
        let sold = months.reduce(0) { $0 + $1.sold }
        let unknown = months.reduce(0) { $0 + $1.unknownCost }
        let returns = months.reduce(0) { $0 + $1.returned }
        let shipping = sales.filter { $0.status == "shipping" }
        let owed = shipping.flatMap { $0.items ?? [] }.compactMap { $0.net?.decimal }.reduce(0, +)
        let notes = ["已确认收货 \(sold) 张", acquisition && unknown > 0 ? "其中 \(unknown) 张成本待补，未计入利润" : nil,
                     acquisition && returns > 0 ? "已扣 \(returns) 笔退货" : nil,
                     shipping.isEmpty ? nil : "另有售出中应收 \(formatAmount(owed))（\(shipping.count) 笔）"]
        VStack(alignment: .leading, spacing: 8) {
            Text(acquisition ? "已实现利润" : "售出到手")
            Text(formatAmount(acquisition ? profit : net)).obiType(.profit, .bold)
                .foregroundStyle(acquisition ? profit < 0 ? ObiInk.red : ObiInk.green : ObiInk.text)
            Divider().padding(.vertical, 7)
            HStack(alignment: .top) {
                metric(acquisition ? "售出到手" : "售出", acquisition ? formatAmount(net) : "\(sold) 张")
                if acquisition {
                    metric("利润率", known > 0 ? ((profit - loss) / known).formatted(.percent.precision(.fractionLength(1))) : "—")
                }
                metric("退货损失", loss == 0 ? "—" : signedAmount(loss), negative: loss < 0)
            }
            Text(notes.compactMap { $0 }.joined(separator: " · ")).obiType(.metadata).lineSpacing(3).foregroundStyle(ObiInk.faint)
        }.obiType(.filter).foregroundStyle(ObiInk.muted).padding(16).obiPanel(14).contentTransition(.numericText())
    }

    private func metric(_ title: String, _ value: String, negative: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
            Text(value).obiType(.input, .bold).foregroundStyle(negative ? ObiInk.red : ObiInk.text)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LedgerStock: View {
    let records: [Record]
    let modules: LedgerModules
    let shipments: ShipmentReadModel
    private struct Bucket: Identifiable {
        let id: String
        let tint: Color
        let rows: [Record]
        var cost: Decimal { rows.compactMap { $0.cost?.decimal }.reduce(0, +) }
        func weight(_ money: Bool) -> CGFloat {
            money ? max(0, CGFloat(NSDecimalNumber(decimal: cost).doubleValue)) : CGFloat(rows.count)
        }
    }
    private var groups: [Bucket] {
        guard modules.circulation else { return [.init(id: "收藏", tint: ObiInk.yellow, rows: records)] }
        return [.init(id: "海外库存", tint: ObiInk.blue, rows: records.filter { $0.status == .overseas }),
                .init(id: "海外在途", tint: ObiInk.violet, rows: records.filter { $0.status == .transit }),
                .init(id: "国内库存", tint: ObiInk.yellow, rows: records.filter { $0.status == .domestic })]
    }
    var body: some View {
        let buckets = groups
        let money = modules.acquisition
        let whole = buckets.reduce(CGFloat.zero) { $0 + $1.weight(money) }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(money ? "钱压在哪 · \(records.count) 张" : "库存").foregroundStyle(ObiInk.muted)
                Spacer()
                Text(money ? formatAmount(buckets.reduce(0) { $0 + $1.cost }) : "\(records.count) 张").obiType(.amount, .bold)
            }
            if buckets.count > 1 && whole > 0 {
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        ForEach(buckets) { bucket in
                            bucket.tint.frame(width: proxy.size.width * bucket.weight(money) / whole)
                        }
                    }.clipShape(Capsule())
                }.frame(height: 10).entryTransition()
            }
            ForEach(buckets) { bucket in
                let unknown = bucket.rows.count { $0.cost == nil }
                let listed = bucket.rows.count { $0.listed == true }
                HStack {
                    if modules.circulation { RoundedRectangle(cornerRadius: 2).fill(bucket.tint).frame(width: 10, height: 10) }
                    Text("\(bucket.id) · \(bucket.rows.count) 张")
                    Spacer()
                    if money { Text(formatAmount(bucket.cost)).obiType(.body, .bold) }
                }
                let transit = bucket.id == "海外在途"
                let details = [transit ? "\(shipments.inTransit.count) 个包裹" : nil,
                               transit ? "含运费" : nil,
                               transit ? shipments.averageTransitDays.map { "按往期平均 \($0) 天到" } : nil,
                               modules.trading && listed > 0 ? "已上架 \(listed) 张" : nil,
                               money && unknown > 0 ? "\(unknown) 张成本待补" : nil].compactMap { $0 }
                if !details.isEmpty {
                    Text(details.joined(separator: " · ")).obiType(.metadata).foregroundStyle(ObiInk.faint).padding(.leading, 18).entryTransition()
                }
            }
            if money { Text("按成本计，日元按买入当天汇率").obiType(.metadata).foregroundStyle(ObiInk.faint) }
        }.obiType(.album).foregroundStyle(ObiInk.text).padding(16).obiPanel(14).contentTransition(.numericText())
    }
}
