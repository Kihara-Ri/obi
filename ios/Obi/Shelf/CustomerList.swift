// 客户委托清单与独立调价，对照 core/price-list.ts、ExportPrices.tsx。逐张一行只写成本和自动价，单位是一颗小按钮（2026-12-26）。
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
                if let cover = item.artworkSource { fields.append(JSONMember("cover", .string(cover))) }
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

    @MainActor func totals(_ renderer: StockRenderer) -> [(label: String, value: String)] {
        guard renderer.price else { return [] }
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
        var parts: [(label: String, value: String)] = []
        if !priced.isEmpty {
            parts.append(("合计 \(priced.count) 张", "¥\(sum)"))
            if paid > 0 { parts.append(("已付定金", "−¥\(paid)")) }
            parts.append(("还需支付", "¥\(max(0, sum - paid))"))
        }
        if priced.count < rows.count { parts.append(("另有 \(rows.count - priced.count) 张", "价格待定")) }
        return parts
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
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let rows = records.compactMap(ShelfEntry.init)
        let custom = records.count { !text($0).isEmpty }
        Section {
            Button { ObiHaptics.tick(); withAnimation(reduced ? nil : LedgerMotion.layout) { expanded.toggle() } } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("调整个别价格").obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                        Text(custom > 0 ? "\(custom) 张手动定价，其余按自动价" : "\(records.count) 张都按自动价，点开可逐张改")
                            .obiType(.caption).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if custom > 0 {
                        Text(String(custom)).obiType(.caption, .semibold).monospacedDigit().foregroundStyle(ObiInk.black)
                            .padding(.horizontal, 7).padding(.vertical, 2).background(ObiInk.yellow, in: Capsule()).entryTransition()
                    }
                    ObiFoldMark(open: expanded)
                }
                .frame(minHeight: 42).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(expanded ? "已展开" : "已收起")
            if expanded { ForEach(rows) { row($0.record).entryTransition() } }
        }
        .ledgerAnimation(value: expanded).ledgerAnimation(value: drafts)
    }

    private func text(_ row: Record) -> String { row.id.flatMap { drafts[$0]?.value } ?? PriceDraft.text(row) }

    @ViewBuilder private func row(_ row: Record) -> some View {
        if let id = row.id, let revision = row.revision {
            let auto = ListPrice(cost: row.cost?.decimal, ask: nil, rate: renderer.rate, fee: renderer.fee, profit: renderer.profit)
            let field = Binding(get: { text(row) }, set: { value in
                drafts[id] = PriceDraft(revision: drafts[id]?.revision ?? revision, value: value)
            })
            let own = !field.wrappedValue.isEmpty
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title ?? "").obiType(.album, .semibold).foregroundStyle(ObiInk.text).lineLimit(1)
                    Text("成本 \(money(row.cost?.decimal))" + (own ? "" : " · 自动 \(money(auto.price))"))
                        .foregroundStyle(ObiInk.muted).contentTransition(.opacity)
                    if own {
                        Button("恢复自动 \(money(auto.price))") { field.wrappedValue = "" }
                            .fontWeight(.semibold).foregroundStyle(ObiInk.link).underline().buttonStyle(.borderless).entryTransition()
                    }
                }
                .obiType(.caption).monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
                ExchangeAmount(title: (row.title ?? "") + " 的售价", value: field,
                               whole: true, placeholder: auto.price.map { "\($0)" } ?? "待定", compactUnit: true).frame(width: 120)
            }
            .padding(.vertical, 4)
        }
    }

    private func money(_ value: Decimal?) -> String { value.map { "¥\($0)" } ?? "待定" }
}
