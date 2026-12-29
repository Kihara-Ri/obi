// 修改费用及允许改价的合单沿用原售出币种。对照 web/src/forms/{SaleCostsForm,SalePrices}.tsx。
import ObiCore
import ObiSync
import ObiTrade
import SwiftUI

struct SaleCostsSheet: View {
    let ledger: LedgerModel
    let card: SaleCardModel
    @State private var form: SaleCostsModel
    private let initialCosts: SaleFees
    private let initialPrices: [String: String]
    /// 私人渠道原先没记过扣费就不显示。按打开时的值定，改成 0 时这一行不会中途消失。
    private let showsPlatformFee: Bool

    init(ledger: LedgerModel, card: SaleCardModel) {
        self.ledger = ledger
        self.card = card
        let model = SaleCostsModel(sale: card.sale, title: TradePresentation.saleTitle(card))
        _form = State(initialValue: model)
        initialCosts = model.costs
        initialPrices = model.prices
        showsPlatformFee = model.showsPlatformFee
    }

    var body: some View {
        let acquisition = LedgerModules(modules: ledger.tables.modules).acquisition
        TradeRatePreview(ledger: ledger, quoteDate: { form.quoteDate(isOnline: $0) }) { online, quote in
            let preview = form.preview(in: ledger.snapshot, isOnline: online, quote: quote)
            TradeForm(ledger: ledger, title: "修改销售费用", submitTitle: "保存费用",
                      edited: initialCosts != form.costs || initialPrices != form.prices,
                      issue: form.issues.first, request: request) {
                if form.canEditPrices {
                    SalePriceRows(entries: card.details.map { .init(id: $0.recordID, record: $0.record) },
                                  prices: form.prices, currency: form.currency, showsCost: acquisition,
                                  edit: { form.setPrice($1, for: $0) })
                }
                Section {
                    SaleFeeRows(costs: form.costs, currency: form.currency, showsPlatformFee: showsPlatformFee,
                                edit: { form.setFee($1, for: $0) })
                } header: {
                    VStack(alignment: .leading, spacing: 10) {
                        if !form.canEditPrices {
                            ForEach(card.details.indices, id: \.self) { index in
                                SaleAlbumLine(record: card.details[index].record, showsCost: acquisition)
                            }
                        }
                        note(saleInfo)
                    }
                    .obiFormMargin(bottom: 10)
                } footer: {
                    summary(preview, online: online, acquisition: acquisition).obiFormMargin(top: 10)
                }
            }
        }
        // 单张放得下就露出后面的页面，合单用全高。
        .obiEditPanel(height: card.details.count > 1 ? nil : 0.66)
        .environment(\.exchangeDay, form.sale.date)
        .environment(\.bookedRate, form.sale.json["rateQuote"]?["rate"]?.moneyValue?.decimal)
    }

    private func summary(_ preview: SalePreview?, online: Bool, acquisition: Bool) -> some View {
        // 离线算不出预览，没改动时直接用已入账的金额。
        let settled = preview == nil && initialCosts == form.costs && initialPrices == form.prices
        return VStack(alignment: .leading, spacing: 10) {
            if !TradeRules.isPrivate(form.sale.channel) { note("平台有多项服务费时填写合计；确认收货后仍可补录、修改。") }
            if form.currency == .jpy { note(online ? "按售出日汇率折算人民币。" : TradePresentation.offlineRate) }
            VStack(alignment: .leading, spacing: 4) {
                TradeAmountLine(net: settled ? card.net : preview?.net, netLabel: card.netLabel,
                                profit: settled ? (acquisition ? card.profit : nil) : preview?.profit,
                                profitLabel: card.profitLabel,
                                missing: acquisition && (settled ? card.hasUnknownProfits : preview?.hasUnknownCosts == true) ? "成本待补" : nil)
                if form.currency == .jpy, let preview, preview.net == nil {
                    Text("暂无售出日汇率，无法预览折算金额。").obiType(.metadata).entryTransition()
                }
                if card.details.count > 1 {
                    Text("扣费、运费、打包费按张数平摊，到手与利润自动更新。").obiType(.metadata)
                }
            }
            .foregroundStyle(ObiInk.muted).dashedNote(vertical: 9)
        }
        .fixedSize(horizontal: false, vertical: true)
        .ledgerAnimation(value: preview)
    }

    private func note(_ text: String) -> some View {
        Text(text).obiType(.caption).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2)
            .ledgerAnimation(value: text)
    }

    private var saleInfo: String {
        let sale = card.sale
        let amount = TradePresentation.originalAmount(yen: form.currency == .jpy ? sale.grossOriginal : nil,
                                                       cny: sale.gross?.decimal)
        let price = form.canEditPrices ? "成交合计" : "成交价"
        return [sale.date?.whenFilled.map { "\(LedgerDate.day($0))售出" }, sale.channel?.whenFilled, "\(price) \(amount)"]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func request() throws -> TradeRequest {
        try TradeFormStateError.check(.editCosts, saleID: card.sale.id, in: ledger)
        return try form.save()
    }
}
