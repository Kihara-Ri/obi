// 从只读账本构建交易列表和汇总，对照 web/src/{pages/ShippingPage,pages/TradesPage,forms/detail/ManagePage}.tsx。
import Foundation
import ObiCore

/// 交易记录的网页筛选项。
public enum TradeFilter: String, CaseIterable, Sendable {
    /// 全部交易历史。
    case all
    /// 已确认收货的交易。
    case complete
    /// 已退款，含未发货退款与旧版仅退款。
    case refunded
    /// 已退货。
    case returned

    /// 筛选项标题。
    public var title: String { saleStatusLabel(rawValue) ?? "全部" }
}

/// 售出中统计卡的整单汇总。
public struct ShippingSummary: Equatable, Sendable {
    /// 待确认收货的销售单数。
    public let orderCount: Int
    /// 状态为售出中的副本张数。
    public let recordCount: Int
    /// 超过七天的待收货订单数。
    public let overdueCount: Int
    /// 汇总金额覆盖的订单数，排除有排队写入的订单。
    public let amountOrderCount: Int
    /// 服务器逐张预计到手之和。
    public let net: Decimal?
    /// 成本已知部分的利润之和。全部待补或模块关闭时为 nil。
    public let profit: Decimal?
    /// 是否展示预估利润栏。
    public let showsProfit: Bool
    /// 开启买入模块时成本待补的明细数。
    public let unknownCostCount: Int
    /// 已含在预计到手中的非零定金之和。
    public let deposit: Decimal?
    /// 待确认收货笔数，与张数不同时追加张数。
    public var countLabel: String {
        "\(orderCount) 笔待确认收货" + (recordCount == orderCount ? "" : " · 共 \(recordCount) 张")
    }
    /// 有逾期时显示提醒。
    public var overdueLabel: String? {
        overdueCount > 0 ? "\(overdueCount) 笔已超过 \(SaleCardModel.longWaitDays) 天" : nil
    }
    /// 有成本缺项才显示待补说明。
    public var unknownCostLabel: String? { unknownCostCount > 0 ? "\(unknownCostCount) 张成本待补" : nil }
}

/// 交易记录页顶端的已完成交易汇总。
public struct CompletedTradesSummary: Equatable, Sendable {
    /// 已确认收货的销售单数。
    public let orderCount: Int
    /// 服务器逐张实际到手之和。
    public let net: Decimal?
    /// 已知利润之和。无已知利润的非空交易不显示零值。
    public let profit: Decimal?
    /// 是否展示利润栏。
    public let showsProfit: Bool
    /// 开启买入模块时未计入利润的明细数。
    public let unknownCostCount: Int
    /// 成本待补的说明。
    public var unknownCostLabel: String? {
        unknownCostCount > 0 ? "\(unknownCostCount) 条成本待补，未计入利润" : nil
    }
}

/// 副本管理页中的一笔历史销售。
public struct CopySaleHistory: Equatable, Sendable {
    /// 服务器销售单。
    public let sale: Sale
    /// 仅该副本对应的分摊明细。
    public let item: SaleItem
    /// 网页管理页的状态和到账日期文案。
    public var statusLabel: String? {
        guard let name = sale.status.flatMap(saleStatusLabel) else { return nil }
        return name + (sale.receivedDate.nonEmpty.map { " · 到账 \($0)" } ?? "")
    }
    /// 该副本的人民币到手金额。
    public var net: Money? { item.net }
    /// 已知且开启买入模块时展示利润。
    public let profit: Money?
    /// 已记录的地址或私人交易买家称呼。
    public var address: String? { sale.address.nonEmpty }
}

/// 交易页面的纯读取逻辑，保留服务器数组顺序和逐张分摊。
public enum TradeLedger {
    /// 最早售出在前，同日按创建时间，完全相同则保留服务器行序。
    public static func shipping(_ snapshot: LedgerSnapshot, today: String) -> [SaleCardModel] {
        let records = index(snapshot)
        return snapshot.sales.map(Sale.init).filter { $0.status == "shipping" }
            .sorted { ($0.date ?? "", $0.createdAt ?? "") < ($1.date ?? "", $1.createdAt ?? "") }
            .map { card($0, records: records, showsProfit: acquisition(snapshot), today: today) }
    }
    /// 汇总所有待收货订单，模块关闭时隐藏利润及待补说明。
    public static func shippingSummary(_ snapshot: LedgerSnapshot, today: String,
                                       excludingAmountsFor excluded: Set<[UInt8]> = []) -> ShippingSummary {
        let sales = snapshot.sales.map(Sale.init).filter { $0.status == "shipping" }
        let visibleSales = sales.filter { sale in sale.id.map { !excluded.contains(Array($0.utf8)) } ?? true }
        let amounts = amounts(visibleSales, showsProfit: acquisition(snapshot))
        let deposit = visibleSales.compactMap { $0.deposit?.decimal }.reduce(0, +)
        return ShippingSummary(
            orderCount: sales.count, recordCount: snapshot.records.map(Record.init).count { $0.status == .shipping },
            overdueCount: sales.count { daysSince($0.date, today: today) > SaleCardModel.longWaitDays },
            amountOrderCount: visibleSales.count, net: visibleSales.isEmpty && !sales.isEmpty ? nil : amounts.net,
            profit: amounts.profit, showsProfit: acquisition(snapshot),
            unknownCostCount: amounts.unknown, deposit: deposit == 0 ? nil : deposit
        )
    }

    /// 与网页一致按到账日或售出日倒序，搜索只匹配同一副本的字段。
    public static func history(_ snapshot: LedgerSnapshot, filter: TradeFilter = .all,
                               query: String = "") -> [SaleCardModel] {
        let records = index(snapshot)
        let search = TradeSearch(query)
        let statuses = [TradeFilter.complete.rawValue, TradeFilter.refunded.rawValue, TradeFilter.returned.rawValue]
        return snapshot.sales.map(Sale.init)
            .filter { sale in
                guard let status = sale.status, statuses.contains(status),
                      filter == .all || filter.rawValue == status else { return false }
                return search.isEmpty || (sale.items ?? []).contains { item in
                    record(item.recordId, in: records).map(search.matches) ?? false
                }
            }
            .sorted { ($0.receivedDate.nonEmpty ?? $0.date ?? "") > ($1.receivedDate.nonEmpty ?? $1.date ?? "") }
            .map { card($0, records: records, showsProfit: acquisition(snapshot), today: "") }
    }

    /// 汇总所有已确认收货的销售单，查询或筛选不会改变汇总范围。
    public static func completedSummary(_ snapshot: LedgerSnapshot) -> CompletedTradesSummary {
        let sales = snapshot.sales.map(Sale.init).filter { $0.status == "complete" }
        let showsProfit = acquisition(snapshot)
        let amounts = amounts(sales, showsProfit: showsProfit)
        return CompletedTradesSummary(orderCount: sales.count, net: amounts.net,
                                      profit: showsProfit && sales.isEmpty ? 0 : amounts.profit,
                                      showsProfit: showsProfit, unknownCostCount: amounts.unknown)
    }
    /// 按销售单原序关联每张实物副本。
    public static func details(of sale: Sale, in snapshot: LedgerSnapshot) -> [SaleDetail] {
        details(of: sale, records: index(snapshot))
    }

    /// 为副本详情或确认表单读取一笔销售单。
    public static func card(for sale: Sale, in snapshot: LedgerSnapshot, today: String) -> SaleCardModel {
        card(sale, records: index(snapshot), showsProfit: acquisition(snapshot), today: today)
    }

    /// 管理页按服务器顺序列出该副本的历次交易，含撤销记录。
    public static func copyHistory(_ recordID: String, in snapshot: LedgerSnapshot) -> [CopySaleHistory] {
        let key = Array(recordID.utf8)
        let records = index(snapshot)
        guard (snapshot.modules.map(Modules.init)?.trading ?? true), records[key] != nil else { return [] }
        let showsProfit = acquisition(snapshot)
        return snapshot.sales.map(Sale.init).compactMap { sale in
            guard let item = sale.items?.first(where: { $0.recordId?.utf8.elementsEqual(key) == true }) else { return nil }
            return CopySaleHistory(sale: sale, item: item, profit: showsProfit ? item.profit : nil)
        }
    }

    private static func amounts(_ sales: [Sale], showsProfit: Bool) -> (net: Decimal?, profit: Decimal?, unknown: Int) {
        let items = sales.flatMap { $0.items ?? [] }
        let known = items.compactMap { $0.profit?.decimal }
        return (sum(items.map { $0.net?.decimal }), showsProfit && !known.isEmpty ? known.reduce(0, +) : nil,
                showsProfit ? items.count - known.count : 0)
    }

    private static func acquisition(_ snapshot: LedgerSnapshot) -> Bool {
        (snapshot.modules.map(Modules.init)?.acquisition ?? true)
    }

    private static func daysSince(_ date: String?, today: String) -> Int {
        guard let date = date.flatMap(TradeRules.dateValue), let now = TradeRules.dateValue(today) else { return 0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return max(0, calendar.dateComponents([.day], from: date, to: now).day ?? 0)
    }

    typealias Records = [[UInt8]: Record]
    static func index(_ snapshot: LedgerSnapshot) -> Records {
        Dictionary(snapshot.records.map(Record.init).compactMap { copy in
            copy.id.map { (Array($0.utf8), copy) }
        }, uniquingKeysWith: { first, _ in first })
    }

    private static func record(_ id: String?, in records: Records) -> Record? {
        id.flatMap { records[Array($0.utf8)] }
    }

    private static func details(of sale: Sale, records: Records) -> [SaleDetail] {
        (sale.items ?? []).map { SaleDetail(record: record($0.recordId, in: records), item: $0) }
    }

    private static func card(_ sale: Sale, records: Records, showsProfit: Bool, today: String) -> SaleCardModel {
        SaleCardModel(sale: sale, details: details(of: sale, records: records), showsProfit: showsProfit,
                      waitDays: sale.status == "shipping" ? daysSince(sale.date, today: today) : nil)
    }
}
