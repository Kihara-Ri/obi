// 「定金与发货」和「发货」两张面板，对照 web/src/forms/SaleProgressForm.tsx。收到尾款在 SaleConfirmationSheet。
import ObiCore
import ObiSync
import ObiTrade
import SwiftUI

struct SaleTermsSheet: View {
    let ledger: LedgerModel
    let card: SaleCardModel
    let onQueued: () -> Void
    @State private var form: SaleTermsModel
    @Environment(\.accessibilityReduceMotion) private var reduced

    init(ledger: LedgerModel, card: SaleCardModel, onQueued: @escaping () -> Void = {}) {
        self.ledger = ledger
        self.card = card
        self.onQueued = onQueued
        _form = State(initialValue: SaleTermsModel(sale: card.sale, title: TradePresentation.saleTitle(card)))
    }

    var body: some View {
        @Bindable var model = form
        TradeForm(ledger: ledger, title: "定金与发货", submitTitle: "保存", edited: form.edited, issue: form.issues.first,
                  request: request, onQueued: onQueued) {
            Section {
                SaleProgressRows(draft: $model.draft, people: ledger.saleCustomers, fixed: form.isFixed,
                                 takesDeposit: form.takesDeposit, showsShipped: true)
                if let paid = card.sale.balancePaid { balance(paid) }
            } header: {
                SaleAlbumLines(card: card)
            }
        }
        .obiEditPanel(height: 0.52)
        .environment(\.exchangeDay, card.sale.date ?? TradeRules.today())
    }

    private func balance(_ paid: String) -> some View {
        let value = Binding(get: { !form.draft.balancePaid.isEmpty }, set: { on in
            withAnimation(reduced ? nil : LedgerMotion.layout) { form.draft.balancePaid = on ? paid : "" }
        })
        return Toggle("尾款已收", isOn: value).tint(ObiInk.yellow)
    }

    private func request() throws -> TradeRequest {
        try TradeFormStateError.check(.terms, saleID: card.sale.id, in: ledger)
        return try form.save()
    }
}

struct SaleShipSheet: View {
    let ledger: LedgerModel
    let card: SaleCardModel
    @State private var form: SaleShipModel

    init(ledger: LedgerModel, card: SaleCardModel) {
        self.ledger = ledger
        self.card = card
        _form = State(initialValue: SaleShipModel(sale: card.sale, snapshot: ledger.snapshot,
                                                  title: TradePresentation.saleTitle(card)))
    }

    var body: some View {
        @Bindable var model = form
        let count = form.together.count
        TradeForm(ledger: ledger, title: "发货", submitTitle: count > 1 ? "一起发出 \(count) 笔" : "发货",
                  edited: form.edited, issue: form.issues.first, request: request) {
            Section {
                ObiDateChips(title: "发货日期", day: $model.date)
                if form.takesPostage {
                    // 没改过运费时跟着勾选重新合计。
                    TradeAmountField(title: count > 1 ? "整包运费" : "寄出运费", currency: .cny, integer: false,
                                     reset: count, value: form.postage, edit: { form.postage = $0 }).entryTransition()
                }
            } header: {
                SaleAlbumLines(card: card)
            }
            if !form.mates.isEmpty {
                SaleShipMates(mates: form.mates, snapshot: ledger.snapshot, chosen: $model.chosen)
            }
        }
        .obiEditPanel(height: form.mates.isEmpty ? 0.42 : 0.56)
        .environment(\.exchangeDay, form.date)
    }

    private func request() throws -> TradeRequest {
        for sale in form.together { try TradeFormStateError.check(.ship, saleID: sale.id, in: ledger) }
        return try form.save()
    }
}

/// 面板顶部的专辑行，合单逐张列出。
struct SaleAlbumLines: View {
    let card: SaleCardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(card.details.indices, id: \.self) {
                SaleAlbumLine(record: card.details[$0].record, showsCost: card.showsProfit)
            }
        }
        .obiFormMargin(bottom: 12)
    }
}
