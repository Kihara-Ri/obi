// 以同一表单登记单张和合单售出，对照 web/src/forms/{SaleForm,SalePrices}.tsx。
import ObiCore
import ObiReserve
import ObiSync
import ObiTrade
import SwiftUI

struct SaleSheet: View {
    let ledger: LedgerModel
    let fromBulkBar: Bool
    let delivery: ReserveDelivery?
    let onQueued: @MainActor () -> Void
    @State private var form: SaleFormModel
    private let initial: SaleDraft
    @AppStorage("saleChannel") private var lastChannel = "闲鱼"
    @State private var priceReset = 0
    @State private var showsMore = false

    init(records: [Record], ledger: LedgerModel, lastChannel: String, fromBulkBar: Bool,
         delivery: ReserveDelivery? = nil, onQueued: @escaping @MainActor () -> Void = {}) {
        self.ledger = ledger
        self.fromBulkBar = fromBulkBar
        self.onQueued = onQueued
        self.delivery = delivery
        let deliveryContext = delivery.map { SaleDelivery(personID: $0.personID, name: $0.name) }
        let model = SaleFormModel(records: records, snapshot: ledger.snapshot, lastChannel: lastChannel,
                                  delivery: deliveryContext)
        _form = State(initialValue: model)
        initial = model.draft
    }

    var body: some View {
        @Bindable var model = form
        let acquisition = LedgerModules(ledger.snapshot).acquisition
        TradeRatePreview(ledger: ledger, quoteDate: { form.quoteDate(isOnline: $0) }) { online, quote in
            let preview = form.preview(isOnline: online, quote: quote, showsProfit: acquisition)
            TradeForm(ledger: ledger, title: delivery.map { "交付给 \($0.name)" } ?? TradePresentation.formTitle(bundle: form.isBundle),
                      submitTitle: "确认售出", edited: initial != form.draft,
                      issue: form.issues.first, request: request, onQueued: rememberChannel) {
                SalePriceRows(entries: form.records.map { .init(id: $0.id, record: $0) },
                              prices: form.draft.prices, currency: form.draft.currency,
                              showsCost: acquisition, editsPrices: form.isBundle, reset: priceReset,
                              edit: { form.setPrice($1, for: $0) })
                Section {
                    priceAndCurrency
                    TradeDateField(title: "售出日期", day: $model.draft.date)
                    SaleFeeRows(costs: form.draft.costs, currency: form.draft.currency,
                                showsPlatformFee: form.showsPlatformFee, reset: priceReset,
                                edit: { form.setFee($1, for: $0) })
                    if delivery == nil { channel }
                    else { TradeValue("渠道", "私人") }
                }
                Section {
                    if let delivery {
                        Text(delivery.line(gross: preview?.gross))
                            .foregroundStyle(.secondary).contentTransition(.opacity).entryTransition()
                    }
                    if form.draft.currency == .jpy {
                        let line = TradePresentation.rateLine(online: online, hasPrice: form.total != nil,
                            quoteRequested: form.quoteDate(isOnline: online) != nil, quote: quote, gross: preview?.gross)
                        Text(line).foregroundStyle(.secondary).contentTransition(.opacity)
                            .entryTransition().ledgerAnimation(value: line)
                    }
                    if let preview {
                        SalePreviewAmounts(preview: preview, netLabel: "预计到手", profitLabel: "预估利润",
                                           unknownLabel: "成本待补，利润稍后自动补齐")
                            .entryTransition()
                    }
                } footer: {
                    VStack(alignment: .leading) {
                        if form.isBundle { Text("扣费、运费、打包费按张数平摊") }
                        Text("买家签收、钱款到账后点「确认收货」转为已售出；\(form.showsPlatformFee ? "平台扣费和运费" : "运费")之后仍可修改。")
                            .contentTransition(.opacity)
                    }
                }
                .ledgerAnimation(value: preview)
                .ledgerAnimation(value: form.draft.currency)
                .ledgerAnimation(value: form.showsPlatformFee)
                more
            }
        }
    }

    private var priceAndCurrency: some View {
        VStack(alignment: .leading) {
            if form.isBundle {
                TradeValue("成交合计", TradePresentation.amount(form.total, currency: form.draft.currency))
            } else if let id = form.recordIDs.first {
                TradeAmountField(title: "成交价", currency: form.draft.currency, integer: false,
                                 reset: priceReset, value: form.draft.prices[id] ?? "",
                                 edit: { form.setPrice($0, for: id) })
            }
            Picker("币种", selection: Binding(get: { form.draft.currency }, set: { currency in
                guard currency != form.draft.currency else { return }
                form.switchCurrency(to: currency)
                if currency == .jpy { priceReset += 1 }
            })) {
                Text("円").tag(Currency.jpy)
                Text("元").tag(Currency.cny)
            }
            .pickerStyle(.segmented)
        }
        .ledgerAnimation(value: form.draft.currency)
    }

    private var channel: some View {
        VStack(alignment: .leading) {
            Menu {
                ForEach(form.channels, id: \.self) { channel in
                    Button {
                        form.selectChannel(channel)
                    } label: {
                        if channel == form.draft.channel && !form.showsCustomChannel {
                            Label(channel, systemImage: "checkmark")
                        } else { Text(channel) }
                    }
                }
                Button {
                    form.showsCustomChannel.toggle()
                } label: {
                    Label("自定义渠道", systemImage: "plus")
                }
            } label: {
                TradeValue("渠道", form.draft.channel.whenFilled ?? "自定义渠道")
            }
            .accessibilityLabel("渠道")
            .accessibilityValue(form.draft.channel)
            if form.showsCustomChannel {
                TradeTextField(title: "自定义", prompt: "输入渠道名称", value: form.draft.channel,
                               edit: form.setCustomChannel)
                    .entryTransition()
            }
        }
        .ledgerAnimation(value: form.showsCustomChannel)
    }

    private var more: some View {
        Section {
            DisclosureGroup("更多信息", isExpanded: $showsMore) {
                TradeTextField(title: form.showsPlatformFee ? "买家地址（选填）" : "买家（选填）",
                               prompt: form.showsPlatformFee ? "用于后续数据分析" : "称呼，方便以后查找",
                               value: form.draft.address, edit: { form.draft.address = $0 })
                TradeTextField(title: "订单号", value: form.draft.orderID, edit: { form.draft.orderID = $0 })
                TradeTextField(title: "备注", value: form.draft.note, multiline: true, edit: { form.draft.note = $0 })
            }
        }
        .ledgerAnimation(value: showsMore)
    }

    private func rememberChannel() {
        if delivery == nil { lastChannel = form.draft.channel }
        onQueued()
    }

    private func selectionIsCurrent() -> Bool {
        guard let delivery else {
            return TradeLedger.saleRecords(form.recordIDs, in: ledger.snapshot, fromBulkBar: fromBulkBar) != nil
        }
        let doc = ReserveLedger(ledger.snapshot)
        guard LedgerModules(ledger.snapshot).trading, ReserveQueue.reserve(ledger) == nil,
              let person = doc.people.first(where: { $0.id == delivery.personID }),
              let ready = ReserveDelivery(person, records: ledger.snapshot.records.map(Record.init)) else { return false }
        return ready == delivery && ready.recordIDs == form.recordIDs
    }

    private func request() throws -> TradeRequest {
        let queue = TradeQueuePresentation(ledger.pending)
        guard selectionIsCurrent(), form.recordIDs.allSatisfy({ queue.entry(forCopy: $0) == nil }) else {
            throw TradeFormStateError.selectionChanged
        }
        return try form.save()
    }
}
