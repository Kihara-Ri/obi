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
    @Environment(\.accessibilityReduceMotion) private var reduced

    init(records: [Record], ledger: LedgerModel, lastChannel: String, fromBulkBar: Bool,
         delivery: ReserveDelivery? = nil, onQueued: @escaping @MainActor () -> Void = {}) {
        self.ledger = ledger
        self.fromBulkBar = fromBulkBar
        self.onQueued = onQueued
        self.delivery = delivery
        let deliveryContext = delivery.map { SaleDelivery(personID: $0.personID, name: $0.name) }
        let model = SaleFormModel(records: records, snapshot: ledger.snapshot, lastChannel: lastChannel,
                                  delivery: deliveryContext, paid: delivery?.prices ?? [:])
        _form = State(initialValue: model)
        initial = model.draft
    }

    var body: some View {
        @Bindable var model = form
        let acquisition = LedgerModules(modules: ledger.tables.modules).acquisition
        TradeRatePreview(ledger: ledger, quoteDate: { form.quoteDate(isOnline: $0) }) { online, quote in
            let preview = form.preview(isOnline: online, quote: quote, showsProfit: acquisition)
            TradeForm(ledger: ledger, title: delivery.map { "交付给 \($0.name)" } ?? TradePresentation.formTitle(bundle: form.isBundle),
                      submitTitle: "确认售出", edited: initial != form.draft || form.chosen != SaleShipping.defaults(form.mates),
                      issue: form.issues.first, request: request, onQueued: rememberChannel) {
                if form.isBundle {
                    SalePriceRows(entries: form.records.map { .init(id: $0.id, record: $0) },
                                  prices: form.draft.prices, currency: form.draft.currency,
                                  showsCost: acquisition, reset: priceReset,
                                  settled: form.settledPrice, due: delivery?.due ?? [:], reopen: form.reopenPrice,
                                  edit: { form.setPrice($1, for: $0) })
                }
                Section {
                    priceAndCurrency
                    ObiDateChips(title: "售出日期", day: $model.draft.date)
                    SaleFeeRows(costs: form.draft.costs, currency: form.draft.currency,
                                showsPlatformFee: form.showsPlatformFee, reset: priceReset,
                                edit: { form.setFee($1, for: $0) })
                    SaleProgressRows(draft: $model.draft.progress, people: ledger.saleCustomers, fixed: delivery != nil,
                                     takesDeposit: form.draft.takesDeposit)
                    if delivery == nil { SaleChannelRows(form: form) }
                } header: {
                    if !form.isBundle {
                        SaleAlbumLine(record: form.records.first, showsCost: acquisition).obiFormMargin(bottom: 12)
                    }
                } footer: {
                    SaleSummary(form: form, delivery: delivery, preview: preview, acquisition: acquisition,
                                rateLine: form.draft.currency == .jpy ? TradePresentation.rateLine(
                                    online: online, hasPrice: form.total != nil,
                                    quoteRequested: form.quoteDate(isOnline: online) != nil,
                                    quote: quote, gross: preview?.gross) : nil)
                        .obiFormMargin(top: 12)
                }
                if form.showsMates {
                    SaleShipMates(mates: form.mates, snapshot: ledger.snapshot, chosen: $model.chosen)
                }
                more
            }
        }
        .obiEditPanel()
        .environment(\.exchangeDay, form.draft.date)
        .ledgerAnimation(value: form.draft.currency)
        .ledgerAnimation(value: form.showsPlatformFee)
        .ledgerAnimation(value: form.showsCustomChannel)
    }

    private var priceAndCurrency: some View {
        let binding = Binding(get: { form.draft.currency }, set: { currency in
            guard currency != form.draft.currency else { return }
            form.switchCurrency(to: currency)
            if currency == .jpy { priceReset += 1 }
        })
        return Group {
            if form.isBundle {
                LabeledContent("成交合计") {
                    HStack(spacing: 6) {
                        Text(TradePresentation.amount(form.total, currency: form.draft.currency))
                            .fontWeight(.bold).monospacedDigit().contentTransition(.opacity)
                        if !form.locksCurrency { CurrencySeg(title: "成交合计", selection: binding) }
                    }
                }
            } else if let id = form.recordIDs.first {
                LabeledContent("成交价") {
                    PaidPrice(title: "成交价", amount: form.settledPrice(id), due: delivery?.due[id], reopen: { form.reopenPrice(id) }) {
                        TradeAmountInput(title: "成交价", currency: form.draft.currency, integer: false,
                                         reset: priceReset, value: form.draft.prices[id] ?? "",
                                         edit: { form.setPrice($0, for: id) },
                                         direct: form.locksCurrency ? nil : binding)
                    }
                }
            }
        }
        .ledgerAnimation(value: form.total)
    }

    private var more: some View {
        Section {
            Button { withAnimation(reduced ? nil : LedgerMotion.layout) { showsMore.toggle() } } label: {
                HStack {
                    Text("更多信息").foregroundStyle(ObiInk.muted)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(ObiInk.faint)
                        .rotationEffect(.degrees(showsMore ? 90 : 0)).accessibilityHidden(true)
                }
                .obiType(.control, .medium).frame(minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(showsMore ? "已展开" : "已收起")
            if showsMore {
                TradeTextField(title: form.showsPlatformFee ? "买家地址（选填）" : "买家（选填）",
                               prompt: form.showsPlatformFee ? "用于后续数据分析" : "称呼，方便以后查找",
                               value: form.draft.address, edit: { form.draft.address = $0 }).entryTransition()
                TradeTextField(title: "订单号", value: form.draft.orderID, edit: { form.draft.orderID = $0 }).entryTransition()
                TradeTextField(title: "备注", value: form.draft.note, multiline: true, edit: { form.draft.note = $0 }).entryTransition()
            }
        }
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
        guard LedgerModules(modules: ledger.tables.modules).trading, ReserveQueue.reserve(ledger) == nil,
              let person = doc.people.first(where: { $0.id == delivery.personID }),
              let ready = ReserveDelivery(person, records: ledger.tables.copies, only: Set(delivery.recordIDs)) else { return false }
        return ready == delivery && Set(ready.recordIDs) == Set(form.recordIDs)
    }

    private func request() throws -> TradeRequest {
        let queue = TradeQueuePresentation(ledger.pending)
        guard selectionIsCurrent(), form.recordIDs.allSatisfy({ queue.entry(forCopy: $0) == nil }),
              form.together.allSatisfy({ queue.entry(forSale: $0.id) == nil }) else {
            throw TradeFormStateError.selectionChanged
        }
        return try form.save()
    }
}
