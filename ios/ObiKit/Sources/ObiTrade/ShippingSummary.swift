// 售出中统计卡的数字和文案，对照 web/src/pages/ShippingPage.tsx。
import Foundation

/// 售出中统计卡的整单汇总。
public struct ShippingSummary: Equatable, Sendable {
    /// 售出中的销售单数。
    public let orderCount: Int
    /// 已寄出、等买家收货的笔数。
    public let sentCount: Int
    /// 款项已清、还没寄出的笔数。
    public let shipCount: Int
    /// 等尾款的笔数。
    public let balanceCount: Int
    /// 约定的尾款日已到的笔数。
    public let dueCount: Int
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
    /// 待收的尾款之和。
    public let owed: Decimal?
    /// 各阶段笔数，张数与笔数不同时追加张数。
    public var countLabel: String {
        [sentCount > 0 || orderCount == 0 ? "\(sentCount) 笔待确认收货" : nil,
         shipCount > 0 ? "\(shipCount) 笔待发货" : nil, balanceCount > 0 ? "\(balanceCount) 笔等尾款" : nil,
         recordCount == orderCount ? nil : "共 \(recordCount) 张"].compactMap { $0 }.joined(separator: " · ")
    }
    /// 尾款日到了显示提醒。
    public var dueLabel: String? { dueCount > 0 ? "\(dueCount) 笔尾款到期" : nil }
    /// 有逾期时显示提醒。
    public var overdueLabel: String? {
        overdueCount > 0 ? "\(overdueCount) 笔已超过 \(SaleCardModel.longWaitDays) 天" : nil
    }
    /// 有成本缺项才显示待补说明。
    public var unknownCostLabel: String? { unknownCostCount > 0 ? "\(unknownCostCount) 张成本待补" : nil }
}
