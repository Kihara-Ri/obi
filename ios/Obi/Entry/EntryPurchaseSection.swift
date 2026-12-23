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

    @State private var location: String
    @State private var quote: EntryRate?
    @State private var quotedDay: String?

    init(model: RecordEntryModel, catalog: CatalogService, records: [JSONValue],
         focus: FocusState<EntryAnchor?>.Binding, announced: AccessibilityFocusState<EntryAnchor?>.Binding, title: String? = nil) {
        self.title = title
        self.model = model
        self.catalog = catalog
        self.records = records
        self.focus = focus
        self.announced = announced
        _location = State(initialValue: model.draft.location)
    }

    private var draft: RecordDraft { model.draft }
    private var jpy: Bool { draft.currency == .jpy }
    private var quoteDay: String? { jpy && !draft.price.isEmpty ? draft.date : nil }

    var body: some View {
        Section {
            if model.modules.acquisition {
                moneyRows
                shop
            }
            if model.modules.circulation && model.originalRecord == nil {
                VStack(alignment: .leading) {
                    Text("入库位置")
                    Picker("入库位置", selection: Binding(get: { draft.status }, set: model.setStatus)) {
                        Text("海外库存").tag("overseas")
                        Text("国内库存").tag("domestic")
                    }
                    .pickerStyle(.segmented)
                    .focusable()
                    .focused(focus, equals: .status)
                    .accessibilityFocused(announced, equals: .status)
                }
                .id(EntryAnchor.status)
            }
        } header: {
            if let title { ObiFormTitle(text: title) } else { ObiSectionTitle(text: "购买信息") }
        }
        .obiFormRows(title != nil)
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
            Text(paidHint).obiType(.control).foregroundStyle(.secondary)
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
            Text(model.originalRecord == nil ? costText : referenceRate).obiType(.control).foregroundStyle(.secondary)
                .contentTransition(.opacity).entryTransition()
                .ledgerAnimation(value: costText)
        }
    }

    private var shop: some View {
        let locations = records.compactMap { $0["location"]?.stringValue }
        let all = EntryShopSuggestions.sorted(locations)
        let matches = EntryShopSuggestions.sorted(locations, matching: location)
        let suggestions = focus.wrappedValue == .location && !matches.isEmpty ? matches : all
        return VStack(alignment: .leading, spacing: 8) {
            LabeledContent {
                TextField("店铺名称，可搜已有店铺", text: $location)
                    .accessibilityLabel("购买渠道")
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .entryInputFocus(focus, at: .location)
                    .accessibilityFocused(announced, equals: .location)
                    .onChange(of: location) { _, value in
                        if value != draft.location { model.setLocation(value) }
                    }
            } label: { Text("购买渠道") }
            if !suggestions.isEmpty {
                Menu("已有店铺") {
                    ForEach(suggestions, id: \.self) { name in
                        Button(name) {
                            if focus.wrappedValue == .location { focus.wrappedValue = nil }
                            location = name
                            model.setLocation(name)
                        }
                    }
                }
                .obiType(.control)
                .entryTransition()
            }
        }
        .ledgerAnimation(value: suggestions)
        .id(EntryAnchor.location)
    }

    private func amount(_ title: String, _ value: String, _ set: @escaping @MainActor @Sendable (String) -> Void,
                        anchor: EntryAnchor, placeholder: String = "",
                        integer: Bool? = nil) -> some View {
        EntryAmountRow(title: title, anchor: anchor, placeholder: placeholder,
                       integer: integer ?? jpy, modelValue: value, onEdit: set, focus: focus, announced: announced,
                       direct: anchor == .price ? Binding(get: { draft.currency }, set: changeCurrency) : nil)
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
        if model.isOffline { return "联网后由服务器折算" }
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
