// 售出中与更多里的交易记录共用销售单，对照 web/src/pages/{ShippingPage,TradesPage}.tsx。
import ObiCore
import ObiTrade
import SwiftUI

struct TradePage: View {
    let context: TradeContext
    let openStock: () -> Void

    var history = false
    var openShipping: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var day = TradeRules.today()
    @State private var query = ""
    @AppStorage("tradeFilter") private var filter: TradeFilter = .all

    var body: some View {
        let ledger = context.ledger
        let queue = TradeQueuePresentation(ledger.pending)
        let cards = !history ? TradeLedger.shipping(ledger.snapshot, today: day)
            : TradeLedger.history(ledger.snapshot, filter: filter, query: query)
        VStack(spacing: 0) {
            ObiList {
                if !history {
                    shippingSummary(TradeLedger.shippingSummary(ledger.snapshot, today: day,
                                                                    excludingAmountsFor: queue.saleIDs),
                                    hasQueuedSales: !queue.newSales.isEmpty)
                        .entryTransition()
                    ForEach(queue.newSales) { entry in
                        TradeQueueRow(entry: entry, openPending: context.openPending).entryTransition()
                    }
                    if cards.isEmpty && queue.newSales.isEmpty {
                        emptyShipping(circulation: LedgerModules(modules: ledger.tables.modules).circulation)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .entryTransition()
                    }
                } else {
                    completedSummary(TradeLedger.completedSummary(ledger.snapshot))
                    search
                    if cards.isEmpty { emptyHistory.entryTransition() }
                }
                ForEach(cards, id: \.sale.id) { card in
                    SaleCard(card: card, queueEntry: queue.entry(forSale: card.sale.id), context: context)
                        .entryTransition()
                }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await ledger.refresh() }
            .scrollContentBackground(.hidden)
            .ledgerAnimation(value: cards)
            .ledgerAnimation(value: queue)
            .ledgerAnimation(value: typeSize)
        }
        .background(ObiInk.page)
        .ledgerPageMotion(enabled: !history)
        .navigationTitle(history ? "交易记录" : "售出中")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !history { ObiPageTitle(title: "售出中") }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            day = TradeRules.today()
        }
        .ledgerAnimation(value: typeSize)
    }

    private func shippingSummary(_ summary: ShippingSummary, hasQueuedSales: Bool) -> some View {
        let showsAmounts = TradePresentation.showsShippingAmounts(summary, hasQueuedSales: hasQueuedSales)
        return VStack(alignment: .leading, spacing: 10) {
            if showsAmounts {
                HStack(spacing: 16) {
                    summaryFigure("预计到手", TradePresentation.amount(summary.net))
                    if summary.showsProfit {
                        summaryFigure("预估利润", TradePresentation.amount(summary.profit),
                                      ink: summary.profit.map { $0 < 0 ? ObiInk.red : ObiInk.green } ?? ObiInk.text).entryTransition()
                    }
                }
                Divider()
            }
            TagLines(gap: 5) {
                Text(summary.countLabel).contentTransition(.opacity)
                if let due = summary.dueLabel {
                    Text("·  " + due).bold().foregroundStyle(ObiInk.warning).entryTransition()
                }
                if let overdue = summary.overdueLabel {
                    Text("·  " + overdue).bold().foregroundStyle(ObiInk.warning).entryTransition()
                }
            }
            if let deposit = summary.deposit {
                TradeValue("含已收定金", TradePresentation.amount(deposit)).entryTransition()
            }
            if let owed = summary.owed {
                TradeValue("待收尾款", TradePresentation.amount(owed)).entryTransition()
            }
            if let unknown = summary.unknownCostLabel { Text(unknown).foregroundStyle(ObiInk.muted).entryTransition() }
        }
        .obiType(.filter).foregroundStyle(ObiInk.muted)
        .padding(.horizontal, 19).padding(.vertical, 15).frame(maxWidth: .infinity, alignment: .leading).obiPanel(14).shelfInset(18)
        .ledgerAnimation(value: summary)
    }

    private func summaryFigure(_ label: String, _ value: String, ink: Color = ObiInk.text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).obiType(.caption).frame(minHeight: 19)
            Text(value).obiType(.amount, .bold).monospacedDigit().minimumScaleFactor(0.7).foregroundStyle(ink).contentTransition(.numericText())
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func completedSummary(_ summary: CompletedTradesSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TagLines(gap: 18) {
                Text("已完成 \(Text(String(summary.orderCount)).bold().foregroundColor(ObiInk.text)) 笔")
                Text("到手 \(Text(TradePresentation.amount(summary.net)).bold().foregroundColor(ObiInk.text))")
                if summary.showsProfit {
                    let ink = ObiInk.text
                    Text("利润 \(Text(TradePresentation.amount(summary.profit)).bold().foregroundColor(ink))")
                }
            }.frame(minHeight: 20)
            if let unknown = summary.unknownCostLabel {
                Text(unknown).obiType(.caption).frame(minHeight: 19).foregroundStyle(ObiInk.faint).entryTransition()
            }
        }
        .obiType(.control).foregroundStyle(ObiInk.muted).contentTransition(.numericText())
        .padding(.horizontal, 19).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading).obiPanel(14).shelfInset(18)
        .ledgerAnimation(value: summary)
    }

    private var search: some View {
        Group {
            ObiSegments(values: TradeFilter.allCases, selection: $filter) { option in
                Text(option.title)
            }.shelfInset(8)
            ShelfSearchField(prompt: TradePresentation.searchPrompt, query: $query)
                .accessibilityLabel("搜索交易").shelfInset(18)
        }
    }

    private func emptyShipping(circulation: Bool) -> some View {
        let stock = TradePresentation.stockName(circulation: circulation)
        return OrderEmpty(symbol: "◨", title: "没有售出中的专辑",
                          message: "在\(stock)点击「记录售出」后，专辑会在这里等待买家签收。",
                          button: "查看\(stock)", action: openStock)
    }

    private var emptyHistory: some View {
        OrderEmpty(symbol: "↗", title: "还没有已完成的交易",
                   message: "售出中的交易在买家签收、钱款到账后点「确认收货」，就会到这里。",
                   button: "查看售出中", action: openShipping)
    }
}
