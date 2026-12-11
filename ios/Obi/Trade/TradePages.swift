// 使用一个交易标签浏览售出中与交易记录，对照 web/src/pages/{ShippingPage,TradesPage}.tsx。
import ObiCore
import ObiTrade
import SwiftUI

struct TradePage: View {
    let context: TradeContext
    let openStock: () -> Void

    private enum Page: Hashable { case shipping, history }

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var page: Page = .shipping
    @State private var day = TradeRules.today()
    @State private var query = ""
    @AppStorage("tradeFilter") private var filter: TradeFilter = .all

    var body: some View {
        let ledger = context.ledger
        let queue = TradeQueuePresentation(ledger.pending)
        let cards = page == .shipping ? TradeLedger.shipping(ledger.snapshot, today: day)
            : TradeLedger.history(ledger.snapshot, filter: filter, query: query)
        VStack(spacing: 0) {
            Picker("交易页面", selection: $page) {
                Text("售出中").tag(Page.shipping)
                Text("交易记录").tag(Page.history)
            }
            .modifier(TradePagePickerStyle(accessibilitySize: typeSize.isAccessibilitySize))
            .padding(.horizontal)
            .padding(.vertical, 8)

            List {
                if page == .shipping {
                    shippingSummary(TradeLedger.shippingSummary(ledger.snapshot, today: day,
                                                                excludingAmountsFor: queue.saleIDs),
                                    hasQueuedSales: !queue.newSales.isEmpty)
                    ForEach(queue.newSales) { entry in
                        TradeQueueRow(entry: entry, openPending: context.openPending).entryTransition()
                    }
                    if cards.isEmpty && queue.newSales.isEmpty {
                        emptyShipping(circulation: LedgerModules(ledger.snapshot).circulation)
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
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await ledger.refresh() }
            .ledgerAnimation(value: page)
            .ledgerAnimation(value: cards)
            .ledgerAnimation(value: queue)
            .ledgerAnimation(value: typeSize)
        }
        .navigationTitle("交易")
        .copyDetails(model: ledger, covers: context.covers)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            day = TradeRules.today()
        }
        .ledgerAnimation(value: typeSize)
    }

    private func shippingSummary(_ summary: ShippingSummary, hasQueuedSales: Bool) -> some View {
        let showsAmounts = TradePresentation.showsShippingAmounts(summary, hasQueuedSales: hasQueuedSales)
        return Section {
            if showsAmounts {
                TradeValue("预计到手", TradePresentation.amount(summary.net)).entryTransition()
                if summary.showsProfit {
                    TradeValue("预估利润", TradePresentation.amount(summary.profit)).entryTransition()
                }
            }
            Text(summary.countLabel).contentTransition(.opacity)
            if let deposit = summary.deposit {
                TradeValue("含已收定金", TradePresentation.amount(deposit)).entryTransition()
            }
            if let overdue = summary.overdueLabel {
                Label(overdue, systemImage: "clock.badge.exclamationmark").contentTransition(.opacity)
                    .entryTransition()
            }
            if let unknown = summary.unknownCostLabel { Text(unknown).foregroundStyle(.secondary).entryTransition() }
        }
        .ledgerAnimation(value: summary)
    }

    private func completedSummary(_ summary: CompletedTradesSummary) -> some View {
        Section {
            TradeValue("已完成", "\(summary.orderCount) 笔")
            TradeValue("到手", TradePresentation.amount(summary.net))
            if summary.showsProfit {
                TradeValue("利润", TradePresentation.amount(summary.profit)).entryTransition()
            }
            if let unknown = summary.unknownCostLabel {
                Text(unknown).foregroundStyle(.secondary).entryTransition()
            }
        }
        .ledgerAnimation(value: summary)
    }

    private var search: some View {
        Section {
            HStack {
                Image(systemName: "magnifyingglass").accessibilityHidden(true)
                TextField(TradePresentation.searchPrompt, text: $query).accessibilityLabel("搜索交易")
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Label("清除搜索", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .entryTransition()
                }
            }
            .ledgerAnimation(value: query.isEmpty)
            Picker("交易状态", selection: $filter) {
                ForEach(TradeFilter.allCases, id: \.self) { filter in
                    Text(filter.title).tag(filter)
                }
            }
            .modifier(TradePagePickerStyle(accessibilitySize: typeSize.isAccessibilitySize))
        }
    }

    private func emptyShipping(circulation: Bool) -> some View {
        let stock = TradePresentation.stockName(circulation: circulation)
        return ContentUnavailableView {
            Label("没有售出中的专辑", systemImage: "shippingbox")
        } description: {
            Text("在\(stock)点击「记录售出」后，专辑会在这里等待买家签收。")
        } actions: {
            Button("查看\(stock)", action: openStock)
        }
    }

    private var emptyHistory: some View {
        ContentUnavailableView {
            Label("还没有已完成的交易", systemImage: "arrow.up.right")
        } description: {
            Text("售出中的交易在买家签收、钱款到账后点「确认收货」，就会到这里。")
        } actions: {
            Button("查看售出中") { page = .shipping }
        }
    }
}

/// 分段在辅助功能字号下改用原生菜单，以完整显示所有选项。
private struct TradePagePickerStyle: ViewModifier {
    let accessibilitySize: Bool

    func body(content: Content) -> some View {
        if accessibilitySize { content.pickerStyle(.menu) }
        else { content.pickerStyle(.segmented) }
    }
}
