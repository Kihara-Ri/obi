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

    init(ledger: LedgerModel, card: SaleCardModel) {
        self.ledger = ledger
        self.card = card
        let model = SaleCostsModel(sale: card.sale, title: TradePresentation.saleTitle(card))
        _form = State(initialValue: model)
        initialCosts = model.costs
        initialPrices = model.prices
    }

    var body: some View {
        let acquisition = LedgerModules(ledger.snapshot).acquisition
        TradeRatePreview(ledger: ledger, quoteDate: { form.quoteDate(isOnline: $0) }) { online, quote in
            let preview = form.preview(in: ledger.snapshot, isOnline: online, quote: quote)
            TradeForm(ledger: ledger, title: "修改销售费用", submitTitle: "保存费用",
                      edited: initialCosts != form.costs || initialPrices != form.prices,
                      issue: form.issues.first, request: request) {
                SalePriceRows(entries: card.details.map { .init(id: $0.recordID, record: $0.record) },
                              prices: form.prices, currency: form.currency, showsCost: acquisition,
                              editsPrices: form.canEditPrices, edit: { form.setPrice($1, for: $0) })
                Section {
                    Text(saleInfo).foregroundStyle(.secondary)
                    if form.sale.isAgentOrder {
                        Label("闲鱼同步的订单成交价以订单为准", systemImage: "lock")
                            .obiType(.control)
                    }
                    SaleFeeRows(costs: form.costs, currency: form.currency, showsPlatformFee: form.showsPlatformFee,
                                edit: { form.setFee($1, for: $0) })
                } footer: {
                    if !TradeRules.isPrivate(form.sale.channel) {
                        Text("平台有多项服务费时填写合计；确认收货后仍可补录、修改。")
                    }
                }
                Section {
                    if form.currency == .jpy {
                        Text(online ? "按售出日汇率折算人民币。" : TradePresentation.offlineRate)
                            .foregroundStyle(.secondary).contentTransition(.opacity).ledgerAnimation(value: online)
                    }
                    if let preview {
                        SalePreviewAmounts(preview: preview, netLabel: card.netLabel, profitLabel: card.profitLabel,
                                           unknownLabel: "成本待补")
                            .entryTransition()
                        if form.currency == .jpy && preview.net == nil {
                            Text("暂无售出日汇率，无法预览折算金额。")
                                .foregroundStyle(.secondary).entryTransition()
                        }
                    }
                } footer: {
                    if card.details.count > 1 { Text("扣费、运费、打包费按张数平摊，到手与利润自动更新。") }
                }
                .ledgerAnimation(value: preview)
            }
        }
        .environment(\.exchangeDay, form.sale.date)
        .environment(\.bookedRate, form.sale.json["rateQuote"]?["rate"]?.moneyValue?.decimal)
    }

    private var saleInfo: String {
        let sale = card.sale
        let amount = TradePresentation.originalAmount(yen: form.currency == .jpy ? sale.grossOriginal : nil,
                                                       cny: sale.gross?.decimal)
        let price = form.canEditPrices ? "成交合计" : "成交价"
        return [sale.date?.whenFilled.map { "\($0) 售出" }, sale.channel?.whenFilled, "\(price) \(amount)"]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func request() throws -> TradeRequest {
        try TradeFormStateError.check(.editCosts, saleID: card.sale.id, in: ledger)
        return try form.save()
    }
}
