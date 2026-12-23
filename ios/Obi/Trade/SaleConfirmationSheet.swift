// 销售动作的二次确认和日期、退款金额录入，对照 web/src/forms/ConfirmForm.tsx。
import ObiCore
import ObiSync
import ObiTrade
import SwiftUI

struct SaleConfirmationSheet: View {
    let ledger: LedgerModel
    let card: SaleCardModel
    @State private var form: SaleConfirmationModel
    private let onQueued: () -> Void
    private let initialDate: String
    private let initialRefund: String
    private let initialPostage: String

    init(ledger: LedgerModel, card: SaleCardModel, action: SaleAction, onQueued: @escaping () -> Void = {}) {
        self.onQueued = onQueued
        self.ledger = ledger
        self.card = card
        let model = SaleConfirmationModel(action: action, sale: card.sale, title: TradePresentation.saleTitle(card))
        _form = State(initialValue: model)
        initialDate = model.date
        initialRefund = model.refund
        initialPostage = model.returnPostage
    }

    var body: some View {
        @Bindable var model = form
        let modules = LedgerModules(ledger.snapshot)
        TradeForm(ledger: ledger, title: form.action.title, submitTitle: form.confirmationTitle,
                  role: form.action == .cancel ? .destructive : nil,
                  canSubmit: form.canConfirm, edited: edited,
                  issue: form.issues.first, request: request, onQueued: onQueued) {
            if form.action == .receive {
                receiveSummary(acquisition: modules.acquisition)
                Section {
                    TradeDateField(title: "到账日期", day: $model.date)
                }
            }
            if form.action == .refund {
                refundFields(modules: modules)
            } else {
                Section {
                    Text(TradePresentation.confirmationNote(form.action, sale: card.sale, acquisition: modules.acquisition))
                        .contentTransition(.opacity)
                    if form.action == .receive {
                        Label("确认后不再支持退款操作。", systemImage: "exclamationmark.triangle")
                    }
                    if form.showsReturnPostage { postageField }
                }
                .ledgerAnimation(value: modules.acquisition)
            }
        }
        .environment(\.exchangeDay, form.date)
    }

    private var edited: Bool {
        form.date != initialDate || form.refund != initialRefund || form.returnPostage != initialPostage || form.mode != nil
    }

    private func receiveSummary(acquisition: Bool) -> some View {
        Section {
            TradeValue("到手", TradePresentation.amount(card.net))
            if acquisition {
                TradeValue("利润", card.hasUnknownProfits ? "待补" : TradePresentation.amount(card.profit))
                    .entryTransition()
            }
            if card.details.count > 1 { Text("\(card.details.count) 张合计") }
            ForEach(card.charges, id: \.label) { charge in
                TradeValue(charge.label, TradePresentation.originalAmount(yen: charge.yen, cny: charge.cny))
            }
            Text(([card.sale.channel?.whenFilled, card.sale.date?.whenFilled.map { "\($0) 售出" }])
                .compactMap { $0 }.joined(separator: " · "))
                .foregroundStyle(.secondary)
        }
        .ledgerAnimation(value: acquisition)
    }

    private func refundFields(modules: LedgerModules) -> some View {
        @Bindable var model = form
        return Section {
            Picker("退款场景", selection: $model.mode) {
                Text("请选择").tag(nil as SaleRefundMode?)
                ForEach(SaleRefundMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(Optional(mode))
                }
            }
            .obiMenuRow("退款场景")
            Text(TradePresentation.refundNote(form.mode, circulation: modules.circulation))
                .foregroundStyle(.secondary).contentTransition(.opacity)
            TradeAmountField(title: "退款总额", currency: .cny, integer: false,
                             value: form.refund, edit: { form.refund = $0 })
            if form.showsReturnPostage { postageField.entryTransition() }
            TradeDateField(title: "处理日期", day: $model.date)
        }
        .ledgerAnimation(value: form.mode)
        .ledgerAnimation(value: modules.circulation)
    }

    private var postageField: some View {
        TradeAmountField(title: "寄回运费", currency: .cny, integer: false, placeholder: "买家承担就留空",
                         value: form.returnPostage, edit: { form.returnPostage = $0 })
    }

    private func request() throws -> TradeRequest {
        try TradeFormStateError.check(form.action, saleID: card.sale.id, in: ledger)
        return try form.save()
    }
}
