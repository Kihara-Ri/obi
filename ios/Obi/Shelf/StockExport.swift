// 库存与客户委托清单，价格口径对照 core/price-list.ts。生成的文件只交给系统分享面板。
import ObiCore
import ObiReserve
import ObiSync
import SwiftUI
import UniformTypeIdentifiers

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

struct ListPDF: Transferable {
    let data: Data
    let date: String
    var title = "唱片一览"
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { (item: ListPDF) in item.data }
            .suggestedFileName { "\($0.title)-\($0.date).pdf" }
    }
}

struct StockExport: View {
    let model: LedgerModel
    let covers: CoverLoader?
    var customerID: String?
    @State private var drafts: [String: PriceDraft] = [:]
    @State private var message: String?
    @State private var operation: UUID?
    private func customer(_ snapshot: LedgerSnapshot) -> CustomerList? {
        guard let customerID, let person = ReserveLedger(snapshot).people.first(where: { $0.id == customerID }) else { return nil }
        return CustomerList(person, records: snapshot.records.map(Record.init))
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
    @State private var footer = ""
    @State private var pdf: ListPDF?
    @State private var busy = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let order = customer(model.snapshot)
        let sections = customerID == nil ? StockSection.sections(model.snapshot) : order?.sections ?? []
        let priced = sections.flatMap(\.rows).filter { $0.id != nil }
        let values = [price ? profit : "", price || cost ? rate : "", price || cost ? fee : ""]
        let valid = values.allSatisfy { $0.isEmpty || $0.wholeMatch(of: /[0-9]{1,9}/) != nil }
        VStack {
            HStack {
                Text(order?.name ?? "导出唱片一览").obiType(.body, .semibold)
                Spacer()
                Button("关闭", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).frame(width: 40, height: 40)
            }.padding(.top)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        ForEach(sections) { section in
                            HStack(spacing: 5) {
                                Circle().fill(section.id == "国内现货" ? ObiInk.green :
                                                section.id == "在途" ? ObiInk.warning : ObiInk.faint).frame(width: 7, height: 7)
                                Text(section.id)
                                Text(String(section.rows.count)).bold()
                            }.obiType(.caption).padding(8).background(ObiInk.track, in: Capsule())
                        }
                        if sections.isEmpty { Text("没有可以列出的专辑") }
                    }
                    VStack(spacing: 14) {
                        Toggle("显示售价", isOn: $price)
                        if price { amount("每张利润", $profit, "元").entryTransition() }
                        Divider()
                        Toggle("显示成本", isOn: $cost)
                        if order == nil { Toggle("附实物照片", isOn: $photos) }
                        if price || cost {
                            amount("人工费比例", $rate, "%").entryTransition()
                            amount("每张固定人工费", $fee, "元").entryTransition()
                        }
                    }.padding().obiPanel(14)
                    if price || cost {
                        Text("对外成本含人工费，售价优先使用单独定价。成本未补且未定价的标为「" + (order == nil ? "询价" : "待定") + "」。")
                            .obiType(.caption).foregroundStyle(ObiInk.muted).entryTransition()
                    }
                    Text("页脚说明（每页底部）").obiType(.caption, .semibold).foregroundStyle(ObiInk.muted)
                    TextField("如：微信 xxx，价格 12 月内有效", text: $footer).padding(10).obiPanel(10, fill: ObiInk.track)
                    if price && !priced.isEmpty {
                        IndividualPrices(records: priced, renderer: renderer(order), drafts: $drafts).entryTransition()
                    }
                    if let message { Text(message).foregroundStyle(ObiInk.red).entryTransition() }
                    if !valid { Text("请输入不超过 9 位的非负整数").foregroundStyle(ObiInk.red) }
                    if failed { Text("部分图片未能读取，已略过。可联网后重新生成。").foregroundStyle(ObiInk.warning) }
                }.obiType(.control).tint(ObiInk.yellow).disabled(busy)
            }.scrollDismissesKeyboard(.interactively)
            HStack {
                if pdf == nil { Button("取消") { dismiss() }.buttonStyle(ObiActionStyle(primary: false)) }
                Button(busy ? "正在生成…" : pdf == nil ? "导出 PDF" : "重新生成") {
                    busy = true
                }.disabled(!valid || busy || sections.isEmpty).buttonStyle(ObiActionStyle(primary: pdf == nil))
                if let pdf {
                    ShareLink(item: pdf, preview: SharePreview(pdf.title)) { Text("分享 PDF") }
                        .buttonStyle(ObiActionStyle(primary: true)).entryTransition()
                }
            }
        }.padding(.horizontal, 16).foregroundStyle(ObiInk.text).background(ObiInk.panel)
        .presentationDetents([.fraction(0.77), .large]).presentationDragIndicator(.visible)
        .ledgerAnimation(value: price).ledgerAnimation(value: cost).ledgerAnimation(value: busy)
        .ledgerAnimation(value: pdf != nil).ledgerAnimation(value: valid).ledgerAnimation(value: failed)
        .onChange(of: [String(price), String(cost), String(photos), profit, rate, fee, footer]) { pdf = nil }
        .onChange(of: model.snapshot.records) { pdf = nil }
        .onChange(of: model.snapshot.settings) { pdf = nil }
        .onChange(of: drafts) { pdf = nil; message = nil }
        .ledgerAnimation(value: message).interactiveDismissDisabled(busy)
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
                    let fresh = model.snapshot.records.map(Record.init)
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
                guard snapshot.records == model.snapshot.records, snapshot.settings == model.snapshot.settings
                else { throw PriceDraft.Failure.stale }
                (pdf, failed) = result
            } catch { message = error.localizedDescription }
        }
    }

    private func amount(_ title: String, _ text: Binding<String>, _ unit: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            if unit == "%" {
                TextField("0", text: text).accessibilityLabel(title).keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing).frame(width: 92).textFieldStyle(.roundedBorder)
                Text(unit)
            } else { ExchangeAmount(title: title, value: text, whole: true).frame(width: 165) }
        }
    }
}
