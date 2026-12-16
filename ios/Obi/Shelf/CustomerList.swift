// 客户委托清单与独立调价，对照 core/price-list.ts、ExportPrices.tsx。
import ObiCore
import ObiReserve
import ObiSync
import SwiftUI

struct CustomerList {
    let sections: [StockSection]
    let name: String
    let person: ReservePerson
    var deposits: [String: Decimal] = [:]
    var requirements: [String: String] = [:]

    init(_ person: ReservePerson, records: [Record]) {
        self.person = person
        name = person.name + " · 委托清单"
        let byID = Dictionary(records.compactMap { r in r.id.map { ($0, r) } }, uniquingKeysWith: { a, _ in a })
        var ready = [Record](), coming = [Record](), bought = [Record](), wanted = [Record]()
        for item in person.openOrders.flatMap(\.items) where item.status != .delivered {
            if item.status == .found, let id = item.recordID, let row = byID[id] {
                if row.status == .domestic { ready.append(row) } else { coming.append(row) }
                deposits[id] = item.deposit?.decimal
            } else {
                var fields = [JSONMember("title", .string(item.title)), JSONMember("artist", .string(item.artist)),
                              JSONMember("reserveItem", .string(item.id))]
                if let cover = item.cover?.whenFilled { fields.append(JSONMember("cover", .string(cover))) }
                let row = Record(.object(fields))
                requirements[item.id] = item.requirement
                deposits[item.id] = item.deposit?.decimal
                if item.status == .found && item.recordID == nil { bought.append(row) } else { wanted.append(row) }
            }
        }
        sections = [StockSection(id: "已到货", rows: ready.sorted(by: StockSection.ordered)),
                    StockSection(id: "已买到", rows: coming.sorted(by: StockSection.ordered) + bought.sorted(by: StockSection.ordered)),
                    StockSection(id: "还在找", rows: wanted.sorted(by: StockSection.ordered))].filter { !$0.rows.isEmpty }
    }

    @MainActor func totals(_ renderer: StockRenderer) -> String {
        guard renderer.price else { return "" }
        let rows = sections.flatMap(\.rows).filter { $0.id != nil }
        let priced = rows.compactMap { row -> (String, Decimal)? in
            guard let id = row.id, let price = renderer.pricing(row).price else { return nil }
            return (id, price)
        }
        let ids = Set(priced.map { $0.0 })
        let sum = priced.reduce(Decimal.zero) { $0 + $1.1 }
        var paid = Decimal.zero
        for order in person.orders {
            let hits = order.items.filter { $0.status == .found && ids.contains($0.recordID ?? "") }
            guard !hits.isEmpty else { continue }
            paid += hits.compactMap { $0.deposit?.decimal }.reduce(0, +)
            if order.depositSaleID == nil { paid += order.legacyDeposit?.decimal ?? 0 }
        }
        var parts: [String] = []
        if !priced.isEmpty {
            parts.append("合计 \(priced.count) 张  ¥\(sum)")
            if paid > 0 { parts.append("已付定金  −¥\(paid)") }
            parts.append("还需支付  ¥\(max(0, sum - paid))")
        }
        if priced.count < rows.count { parts.append("另有 \(rows.count - priced.count) 张价格待定") }
        return parts.joined(separator: "    ")
    }
}

struct PriceDraft: Equatable {
    let revision: Int
    var value: String
    static func text(_ row: Record) -> String {
        guard let amount = row.askPrice?.decimal else { return "" }
        return NSDecimalNumber(decimal: amount).stringValue
    }
    static func changes(_ rows: [Record], _ drafts: [String: PriceDraft]) throws -> Data? {
        var changes: [[String: Any]] = []
        for (id, draft) in drafts {
            guard let row = rows.first(where: { $0.id == id }) else { throw Failure.stale }
            if draft.value == text(row) { continue }
            guard draft.revision == row.revision else { throw Failure.stale }
            guard draft.value.isEmpty || draft.value.wholeMatch(of: /[0-9]+/) != nil else { throw Failure.invalid }
            changes.append(["id": id, "revision": draft.revision, "askPrice": draft.value])
        }
        return changes.isEmpty ? nil : try JSONSerialization.data(withJSONObject: ["items": changes])
    }
    enum Failure: LocalizedError {
        case stale, invalid, waiting
        var errorDescription: String? {
            switch self {
            case .stale: "副本资料已变化，请重新打开清单核对。"
            case .invalid: "请填写非负整数，或清空以恢复自动价格。"
            case .waiting: "调价尚未同步，请在设置的待处理中核对，完成后再导出。"
            }
        }
    }
}

struct IndividualPrices: View {
    let records: [Record]
    let renderer: StockRenderer
    @Binding var drafts: [String: PriceDraft]
    @State private var expanded = false
    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            ForEach(records.compactMap(ShelfEntry.init)) { item in
                if let id = item.record.id, let revision = item.record.revision {
                    let row = item.record
                    let auto = ListPrice(cost: row.cost?.decimal, ask: nil, rate: renderer.rate, fee: renderer.fee, profit: renderer.profit)
                    let field = Binding(get: { drafts[id]?.value ?? PriceDraft.text(row) }, set: { value in
                        drafts[id] = PriceDraft(revision: drafts[id]?.revision ?? revision, value: value)
                    })
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(row.title ?? "").bold()
                            Text("成本 \(money(row.cost?.decimal)) · 对外 \(money(auto.shown))").foregroundStyle(ObiInk.muted)
                            if !field.wrappedValue.isEmpty {
                                Button("恢复自动 \(money(auto.price))") { field.wrappedValue = "" }.foregroundStyle(ObiInk.link)
                            }
                        }.font(.caption)
                        Spacer()
                        TextField(money(auto.price), text: field).keyboardType(.numberPad)
                            .accessibilityLabel((row.title ?? "") + " 的售价").multilineTextAlignment(.trailing)
                            .frame(width: 82).textFieldStyle(.roundedBorder)
                    }.padding(.vertical, 6)
                }
            }
        } label: {
            VStack(alignment: .leading) {
                Text("调整个别价格").bold()
                Text("共 \(records.count) 张，导出时保存调价").font(.caption).foregroundStyle(ObiInk.muted)
            }
        }.tint(ObiInk.muted).padding().obiPanel(12).ledgerAnimation(value: expanded).ledgerAnimation(value: drafts)
    }
    private func money(_ value: Decimal?) -> String { value.map { "¥\($0)" } ?? "待定" }
}
