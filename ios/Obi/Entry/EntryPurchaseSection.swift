// 共用买入表单与汇率，对照 web/src/forms/PurchaseForm.tsx 和 record/MoneySection.tsx。
import ObiCore
import ObiEntry
import SwiftUI

struct EntryPurchaseSection: View {
    let model: RecordEntryModel
    let catalog: CatalogService
    let records: [JSONValue]
    let focus: FocusState<EntryAnchor?>.Binding
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding
    /// 单独编辑时显示专辑名。
    let title: String?
    let batch: Bool

    @State private var quote: EntryRate?
    @State private var quotedDay: String?

    init(model: RecordEntryModel, catalog: CatalogService, records: [JSONValue],
         focus: FocusState<EntryAnchor?>.Binding, announced: AccessibilityFocusState<EntryAnchor?>.Binding, title: String? = nil, batch: Bool = false) {
        self.title = title
        self.batch = batch
        self.model = model
        self.catalog = catalog
        self.records = records
        self.focus = focus
        self.announced = announced
    }

    private var draft: RecordDraft { model.draft }
    private var jpy: Bool { draft.currency == .jpy }
    private var quoteDay: String? { jpy && !draft.price.isEmpty ? draft.date : nil }

    var body: some View {
        Section {
            if model.modules.acquisition {
                if batch {
                    amount("买入金额", draft.price, model.setPrice, anchor: .price, placeholder: "必填，0 也可").id(EntryAnchor.price)
                    Text("整单优惠、运费与额外费用在批量采购页分摊。").obiType(.caption).foregroundStyle(ObiInk.muted)
                } else {
                    moneyRows
                    EntryShopField(value: draft.location, onChange: model.setLocation, locations: records.compactMap { $0["location"]?.stringValue },
                               focus: focus, announced: announced)
                }
            }
            if !batch && model.modules.circulation && model.originalRecord == nil {
                LabeledContent("入库位置") {
                    ObiSegments(values: ["overseas", "domestic"], selection: Binding(get: { draft.status }, set: model.setStatus),
                                height: 30) { Text($0 == "overseas" ? "海外库存" : "国内库存") }
                        .frame(maxWidth: 190)
                }
                .focusable()
                .focused(focus, equals: .status)
                .accessibilityFocused(announced, equals: .status)
                .id(EntryAnchor.status)
            }
        } header: {
            if let title { ObiFormTitle(text: title) } else {
                ObiSectionTitle(text: "购买信息").listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 6, trailing: 0))
            }
        }
        .environment(\.exchangeDay, draft.date)
        .ledgerAnimation(value: jpy)
        .ledgerAnimation(value: paidHint)
        .ledgerAnimation(value: draft.date.isEmpty)
        .ledgerAnimation(value: referenceRate)
        .task(id: quoteDay) { await loadRate(for: quoteDay) }
    }

    @ViewBuilder private var moneyRows: some View {
        amount("买入金额", draft.price, model.setPrice, anchor: .price, placeholder: "必填，0 也可")
        .id(EntryAnchor.price)
        amount("买入运费", draft.buyPostage, model.setBuyPostage, anchor: .buyPostage)
        amount("优惠", draft.coupon, model.setCoupon, anchor: .coupon)
        if let paidHint {
            Text(paidHint).obiType(.caption).foregroundStyle(ObiInk.muted)
                .contentTransition(.opacity).entryTransition()
        }
        LabeledContent {
            DatePicker("买入日期", selection: Binding(
                get: { EntryPurchaseDay.parse(draft.date) ?? .now },
                set: { model.setDate(EntryPurchaseDay.style.format($0)) }
            ), displayedComponents: .date).labelsHidden().obiCompactPicker()
        } label: { Text("买入日期").accessibilityHidden(true) }
        .focusable()
        .focused(focus, equals: .date)
        .accessibilityFocused(announced, equals: .date)
        .id(EntryAnchor.date)
        if model.originalRecord != nil, draft.date.isEmpty {
            Button("使用今天") { model.setDate(EntryPurchaseDay.style.format(.now)) }
                .entryTransition()
        }
        amount("额外费用", draft.fees, model.setFees, anchor: .fees, integer: false)
        if jpy && (model.originalRecord == nil || quoteDay?.isEmpty == false) {
            Text(model.originalRecord == nil ? costText : referenceRate).obiType(.caption).foregroundStyle(ObiInk.muted)
                .contentTransition(.opacity).entryTransition()
                .ledgerAnimation(value: costText)
        }
    }

    private func amount(_ title: String, _ value: String, _ set: @escaping @MainActor @Sendable (String) -> Void,
                        anchor: EntryAnchor, placeholder: String = "",
                        integer: Bool? = nil) -> some View {
        EntryAmountRow(title: title, anchor: anchor, placeholder: placeholder,
                       integer: integer ?? jpy, modelValue: value, onEdit: set, focus: focus, announced: announced,
                       direct: anchor == .price && !batch ? Binding(get: { draft.currency }, set: changeCurrency) : nil)
    }

    private func changeCurrency(_ value: Currency) {
        guard draft.currency != value else { return }
        if let anchor = focus.wrappedValue, [.price, .buyPostage, .coupon].contains(anchor) {
            focus.wrappedValue = nil
        }
        if value == .jpy, !jpy {
            model.setPrice(EntryAmount.forParsing(draft.price))
            model.setBuyPostage(EntryAmount.forParsing(draft.buyPostage))
            model.setCoupon(EntryAmount.forParsing(draft.coupon))
        }
        model.setCurrency(value)
    }

    private var paidHint: String? {
        EntryAmount.paidHint(price: draft.price, postage: draft.buyPostage, coupon: draft.coupon, currency: draft.currency)
    }

    private var referenceRate: String {
        if model.networkOffline { return model.withoutCatalog ? "联网后折算" : "联网后由服务器折算" }
        guard let day = quoteDay, quotedDay == day, let quote else { return "查询汇率…" }
        return quote.hint(requested: day)
    }

    private var costText: String {
        guard let quoteDay else { return "折合成本 —" }
        let rate = quotedDay == quoteDay ? quote : nil
        let paid = EntryAmount.paid(price: draft.price, postage: draft.buyPostage, coupon: draft.coupon)
        let cost = paid.flatMap { amount in rate?.rate.map { amount * $0 / 100 + (EntryAmount.value(draft.fees) ?? 0) } }
        let costText = cost.map { formatAmount($0, currency: .cny) } ?? "待定"
        return "折合成本 \(costText) · " + (rate?.hint(requested: quoteDay) ?? "查询汇率…")
    }

    private func loadRate(for day: String?) async {
        guard let day, !day.isEmpty else { quote = nil; quotedDay = nil; return }
        let result: JSONValue
        do { result = try await catalog.rate(on: day) }
        catch { result = .object([]) }
        guard !Task.isCancelled else { return }
        quotedDay = day
        quote = EntryRate(result)
    }
}
