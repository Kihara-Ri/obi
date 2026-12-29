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
    @Environment(\.accessibilityReduceMotion) private var reduced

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
        let modules = LedgerModules(modules: ledger.tables.modules)
        TradeForm(ledger: ledger, title: form.action.title, submitTitle: form.confirmationTitle,
                  canSubmit: form.canConfirm, edited: edited,
                  issue: form.issues.first, request: request, onQueued: onQueued) {
            fields(modules: modules)
        }
        .obiEditPanel(height: height)
        .environment(\.exchangeDay, form.date)
    }

    private var height: CGFloat {
        switch form.action {
        case .receive, .refund: 0.52
        case .returnPostage: 0.42
        default: 0.36
        }
    }

    @ViewBuilder private func fields(modules: LedgerModules) -> some View {
        @Bindable var model = form
        let note = TradePresentation.confirmationNote(form.action, sale: card.sale, acquisition: modules.acquisition)
        switch form.action {
        case .receive:
            Section {
                ObiDateChips(title: "到账日期", day: $model.date)
            } header: {
                receiveSummary(acquisition: modules.acquisition).obiFormMargin(bottom: 12)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    hint(note)
                    hint("确认后不再支持退款操作。", ink: ObiInk.warning).fontWeight(.medium)
                }
                .obiFormMargin(top: 10)
            }
        case .payBalance:
            Section {
                ObiDateChips(title: "收款日期", day: $model.date)
            } header: {
                VStack(alignment: .leading, spacing: 4) {
                    TradeAmountLine(net: card.sale.owed, netLabel: "尾款", profit: nil, profitLabel: "")
                    Text("成交价 \(TradePresentation.amount(card.sale.gross?.decimal)) − 已收定金 \(TradePresentation.amount(card.sale.deposit?.decimal))")
                        .obiType(.metadata)
                }
                .monospacedDigit().foregroundStyle(ObiInk.muted).dashedNote(vertical: 9).obiFormMargin(bottom: 12)
            }
        case .refund:
            refundFields(modules: modules)
        case .returnPostage:
            Section { postageField } header: { hint(note).obiFormMargin(bottom: 12) }
        default:
            Section {} header: {
                Text(note).obiType(.body).foregroundStyle(ObiInk.text)
                    .fixedSize(horizontal: false, vertical: true).obiFormMargin()
            }
        }
    }

    private var edited: Bool {
        form.date != initialDate || form.refund != initialRefund || form.returnPostage != initialPostage || form.mode != nil
    }

    private func receiveSummary(acquisition: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TradeAmountLine(net: card.net, netLabel: "到手", profit: acquisition ? card.profit : nil, profitLabel: "利润",
                            missing: acquisition && card.hasUnknownProfits ? "利润待补" : nil,
                            suffix: card.details.count > 1 ? "\(card.details.count) 张合计" : nil)
            Text(card.charges.map { "\(TradePresentation.chargeTitle($0.label)) \(TradePresentation.originalAmount(yen: $0.yen, cny: $0.cny))" }
                .joined(separator: " − ")).obiType(.metadata)
            Text(([card.sale.channel?.whenFilled, card.sale.date?.whenFilled.map { "\(LedgerDate.day($0))售出" }])
                .compactMap { $0 }.joined(separator: " · ")).obiType(.metadata)
        }
        .monospacedDigit().foregroundStyle(ObiInk.muted)
        .fixedSize(horizontal: false, vertical: true)
        .dashedNote(vertical: 9)
        .ledgerAnimation(value: acquisition)
    }

    private func refundFields(modules: LedgerModules) -> some View {
        @Bindable var model = form
        // 寄回运费是列表里的单独一行，增减要用显式动画。
        let mode = Binding(get: { form.mode }, set: { value in
            withAnimation(reduced ? nil : LedgerMotion.layout) { form.mode = value }
        })
        return Section {
            TradeAmountField(title: "退款总额", currency: .cny, integer: false,
                             value: form.refund, edit: { form.refund = $0 })
            if form.showsReturnPostage { postageField.entryTransition() }
            ObiDateChips(title: "处理日期", day: $model.date)
        } header: {
            VStack(alignment: .leading, spacing: 10) {
                ObiSegments(values: SaleRefundMode.allCases.map(Optional.some), selection: mode) {
                    Text($0?.title ?? "")
                }
                .accessibilityElement(children: .contain).accessibilityLabel("退款场景")
                hint(TradePresentation.refundNote(form.mode, circulation: modules.circulation))
            }
            .obiFormMargin(bottom: 12)
        }
    }

    private func hint(_ text: String, ink: Color = ObiInk.muted) -> some View {
        Text(text).obiType(.caption).foregroundStyle(ink).contentTransition(.opacity)
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2)
            .ledgerAnimation(value: text)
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
