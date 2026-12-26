// 库存与客户委托清单，对照 web/src/forms/ExportListForm.tsx，价格口径对照 core/price-list.ts。文件只交给系统分享面板。
import ObiCore
import ObiReserve
import ObiSync
import SwiftUI

struct ListPrice {
    let shown: Decimal?
    let price: Decimal?
    init(cost: Decimal?, ask: Decimal?, rate: Decimal, fee: Decimal, profit: Decimal) {
        func up(_ value: Decimal) -> Decimal {
            var input = value, cents = Decimal(), result = Decimal()
            NSDecimalRound(&cents, &input, 2, .plain)
            NSDecimalRound(&result, &cents, 0, .up)
            return result
        }
        shown = cost.map { up($0 * (1 + rate / 100) + fee) }
        price = ask ?? shown.map { up($0 + profit) }
    }
}

struct StockSection: Identifiable {
    let id: String
    let rows: [Record]
    static func ordered(_ a: Record, _ b: Record) -> Bool {
        func bare(_ text: String?) -> String {
            (text ?? "").lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                .replacingOccurrences(of: "^the ", with: "", options: .regularExpression)
        }
        let left = [a.artist, a.title].map(bare).joined(separator: "\n")
        let right = [b.artist, b.title].map(bare).joined(separator: "\n")
        return left.compare(right, options: .caseInsensitive, locale: Locale(identifier: "zh-CN")) == .orderedAscending
    }
    static func sections(_ snapshot: LedgerSnapshot) -> [Self] {
        let held = Set(ReserveLedger(snapshot).people.flatMap(\.items).filter { $0.status == .found }.compactMap(\.recordID))
        let records = snapshot.records.map(Record.init).filter { !held.contains($0.id ?? "") }
        let order: [(RecordStatus, String)] = [(.domestic, "国内现货"), (.transit, "在途"), (.overseas, "海外")]
        return order.compactMap { status, name in
            let rows = records.filter { $0.status == status }.sorted(by: ordered)
            return rows.isEmpty ? nil : Self(id: name, rows: rows)
        }
    }
}

struct StockExport: View {
    let model: LedgerModel
    let covers: CoverLoader?
    var customerID: String?
    @State private var drafts: [String: PriceDraft] = [:]
    @State private var message: String?
    @State private var operation: UUID?
    /// 草稿里的定价也算进合计，保存前就能核对。
    private func customer(_ snapshot: LedgerSnapshot, _ drafts: [String: PriceDraft] = [:]) -> CustomerList? {
        guard let customerID, let person = ReserveLedger(snapshot).people.first(where: { $0.id == customerID }) else { return nil }
        return CustomerList(person, records: snapshot.records.map { json in
            guard let draft = json["id"]?.stringValue.flatMap({ drafts[$0] }) else { return Record(json) }
            return Record(.object((json.objectMembers ?? []).filter { $0.key != "askPrice" } + [JSONMember("askPrice", .string(draft.value))]))
        })
    }
    private func renderer(_ order: CustomerList?) -> StockRenderer {
        StockRenderer(price: price, cost: cost, photos: customerID == nil && photos, profit: Decimal(string: profit) ?? 0,
                      rate: Decimal(string: rate) ?? 0, fee: Decimal(string: fee) ?? 0, footer: footer, customer: order)
    }
    @AppStorage("list-price") private var price = true
    @AppStorage("list-cost") private var cost = false
    @AppStorage("list-photos") private var photos = true
    @AppStorage("list-profit") private var profit = "50"
    @AppStorage("list-rate") private var rate = "15"
    @AppStorage("list-fee") private var fee = "10"
    @AppStorage("list-footer") private var footer = ""
    @State private var pdf: SharedFile?
    @State private var sharing: SharedFile?
    @State private var leaving = false
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        let order = customer(model.snapshot, drafts)
        let sections = customerID == nil ? StockSection.sections(model.snapshot) : order?.sections ?? []
        let priced = customer(model.snapshot)?.sections.flatMap(\.rows).filter { $0.id != nil } ?? sections.flatMap(\.rows)
        let values = [price ? profit : "", price || cost ? rate : "", price || cost ? fee : ""]
        let valid = values.allSatisfy { $0.isEmpty || $0.wholeMatch(of: /[0-9]{1,9}/) != nil }
        ObiPanelForm(title: order.map { "导出 \($0.person.name) 的委托" } ?? "导出唱片一览",
                     submitTitle: busy ? "正在生成…" : pdf == nil ? "导出 PDF" : "分享 PDF",
                     canSubmit: valid && !sections.isEmpty, busy: busy,
                     message: message ?? (valid ? nil : "请输入不超过 9 位的非负整数"), leaving: $leaving,
                     submit: { if let pdf { sharing = pdf } else { busy = true } }) {
            StockExportOptions(sections: sections, customer: order != nil, priced: priced, price: $price, cost: $cost,
                               photos: $photos, profit: $profit, rate: $rate, fee: $fee)
            if price && !priced.isEmpty {
                IndividualPrices(records: priced, renderer: renderer(order), drafts: $drafts)
            }
            if price, let totals = order?.totals(renderer(order)), !totals.isEmpty { StockTotals(rows: totals) }
            StockExportFooter(footer: $footer)
            if failed {
                Section {} footer: {
                    HStack {
                        Text("部分图片未能读取，已略过。").foregroundStyle(ObiInk.warning)
                        Button("联网后重新生成") { busy = true }.foregroundStyle(ObiInk.link)
                    }
                    .obiType(.caption).obiFormMargin()
                }
                .entryTransition()
            }
        }
        .obiEditPanel(height: 0.77)
        // 取消分享后文件留着，按钮仍可再点。
        .sheet(item: $sharing) { file in
            FileShareSheet(file: file) { done, failed in
                sharing = nil
                if failed { message = "分享失败，请重试" } else if done { leaving = true }
            }
            .presentationDetents([.medium, .large])
        }
        .sensoryFeedback(.success, trigger: pdf != nil) { _, ready in ready }
        .ledgerAnimation(value: price).ledgerAnimation(value: cost)
        .ledgerAnimation(value: pdf != nil).ledgerAnimation(value: failed)
        .onChange(of: [String(price), String(cost), String(photos), profit, rate, fee, footer]) { pdf = nil }
        .onChange(of: model.tables.records) { pdf = nil }
        .onChange(of: model.tables.settings) { pdf = nil }
        .onChange(of: drafts) { pdf = nil; message = nil }
        .task(id: busy) {
            guard busy else { return }
            defer { busy = false }
            pdf = nil
            failed = false
            message = nil
            do {
                if price && model.pending.contains(where: { $0.id == operation || ($0.path == "/api/records" && $0.summary == "清单调价") }) {
                    throw PriceDraft.Failure.waiting
                }
                if price, let body = try PriceDraft.changes(priced, drafts) {
                    let id = UUID()
                    try await model.enqueue(path: "/api/records", body: body, summary: "清单调价", operationID: id)
                    operation = id
                    await model.refresh()
                    guard !model.pending.contains(where: { $0.id == id }) else { throw PriceDraft.Failure.waiting }
                    let fresh = model.tables.copies
                    for (key, draft) in drafts {
                        guard let row = fresh.first(where: { $0.id == key }),
                              row.askPrice?.decimal == Money(draft.value)?.decimal else { throw PriceDraft.Failure.stale }
                    }
                }
                try Task.checkCancellation()
                let snapshot = model.snapshot
                let updated = customer(snapshot)
                let rows = customerID == nil ? StockSection.sections(snapshot) : updated?.sections ?? []
                guard !rows.isEmpty else { throw PriceDraft.Failure.stale }
                let result = await renderer(updated).render(rows, covers: covers)
                guard !Task.isCancelled else { return }
                guard snapshot.records == model.tables.records, snapshot.settings == model.tables.settings
                else { throw PriceDraft.Failure.stale }
                (pdf, failed) = result
                sharing = result.0
            } catch { message = error.localizedDescription }
        }
    }
}
