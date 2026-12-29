// 包裹金额按原币展示，混币仅汇总人民币。
import Foundation
import ObiCore

public struct ShipmentPresentation: Equatable, Sendable {
    public let shipment: Shipment

    public init(_ shipment: Shipment) { self.shipment = shipment }

    public var count: Int { shipment.items?.count ?? 0 }
    public var method: String { shipment.method ?? "包裹" }
    public var batch: String? { shipment.batch.flatMap { $0.isEmpty ? nil : "批次 \($0)" } }
    public var shipped: String? { shipment.date.map { "\(LedgerDate.day($0))发货" } }
    public var entryDate: String? {
        if shipment.status == "arrived" { return shipment.arrivedDate.map { LedgerDate.day($0) } }
        return shipment.date.map { "\(LedgerDate.day($0))发货" }
    }
    public var entryTitle: String { shipment.status == "arrived" ? "运回" : "在途" }
    public var freight: String { amount(shipment.cost?.decimal, shipment.costOriginal?.decimal) }
    private var packingUnit: Currency? { shipment.json["packingCurrency"]?.currencyValue ?? shipment.currency }
    private var dutyUnit: Currency? { shipment.json["dutyCurrency"]?.currencyValue ?? .cny }
    public var dutyLines: AmountLines? {
        let raw = shipment.json["dutyOriginal"]?.moneyValue?.decimal
        let amount = shipment.json["duty"]?.moneyValue?.decimal
        return (raw ?? amount ?? 0) == 0 ? nil : lines(amount, raw, dutyUnit)
    }
    public var hasPacking: Bool { (shipment.packing ?? shipment.packingOriginal).map { $0.decimal != 0 } ?? false }
    public var packing: String? {
        hasPacking ? amount(shipment.packing?.decimal, shipment.packingOriginal?.decimal, packingUnit) : nil
    }
    public var shareTitle: String { dutyLines != nil ? "运输费用分摊" : hasPacking ? "运费+打包分摊" : "运费分摊" }

    private var mixed: Bool {
        (hasPacking && packingUnit != shipment.currency) || (dutyLines != nil && dutyUnit != shipment.currency)
    }

    public func share(_ copy: ShipmentCopy) -> String { amount(copy.total, mixed ? nil : copy.totalOriginal) }

    /// 包裹头部的运费金额：主行为原币（日元）或人民币，副行为折合人民币。
    public var freightLines: AmountLines { lines(shipment.cost?.decimal, shipment.costOriginal?.decimal) }

    /// 包裹头部的打包金额，没有打包费时为空。
    public var packingLines: AmountLines? {
        hasPacking ? lines(shipment.packing?.decimal, shipment.packingOriginal?.decimal, packingUnit) : nil
    }

    public func status(days: Int) -> String {
        if shipment.status == "cancelled" { return "已撤销" }
        if shipment.status == "arrived" {
            if let date = shipment.arrivedDate { return "已签收 \(LedgerDate.day(date))" }
            return "已签收"
        }
        return "在途 \(days) 天"
    }

    /// 每张分摊取服务器逐张明细（运费加打包），不在手机端做除法。
    /// 分摊有尾差时取出现最多的一档并标为约数；任一张缺分摊时主金额显示「待补」。
    public func perCopy(_ copies: [ShipmentCopy]) -> PerCopyShare? {
        guard !copies.isEmpty else { return nil }
        let all = copies.map { lines($0.total, mixed ? nil : $0.totalOriginal) }
        let counts = Dictionary(all.map { ($0, 1) }, uniquingKeysWith: +)
        let common = all.max { (counts[$0] ?? 0) < (counts[$1] ?? 0) } ?? all[0]
        return PerCopyShare(lines: common, approximate: counts.count > 1)
    }

    private func lines(_ cny: Decimal?, _ original: Decimal?, _ unit: Currency? = nil) -> AmountLines {
        let raw = (unit ?? shipment.currency) == .jpy ? nil : original
        let yuan = (cny ?? raw).map(shipmentYuan) ?? (shipment.json["ratePending"]?.boolValue == true ? "待折算" : "待补")
        guard (unit ?? shipment.currency) == .jpy, let original else { return .init(main: yuan, converted: nil) }
        return .init(main: original.formatted(.number.precision(.fractionLength(0))) + " 円", converted: cny == nil ? "待折算" : "≈" + yuan)
    }

    private func amount(_ cny: Decimal?, _ original: Decimal?, _ unit: Currency? = nil) -> String {
        let raw = (unit ?? shipment.currency) == .jpy ? nil : original
        let yuan = (cny ?? raw).map(shipmentYuan) ?? (shipment.json["ratePending"]?.boolValue == true ? "待折算" : "待补")
        guard (unit ?? shipment.currency) == .jpy, let original else { return yuan }
        if cny == nil { return original.formatted(.number.precision(.fractionLength(0))) + " 円（待折算）" }
        return original.formatted(.number.precision(.fractionLength(0))) + " 円（≈\(yuan)）"
    }
}

/// 金额分两行显示：主金额与可选的折合人民币。
public struct AmountLines: Hashable, Sendable {
    public let main: String
    public let converted: String?
}

/// 包裹头部「每张」格：服务器分摊里最常见的一档，有尾差时 approximate 为真。
public struct PerCopyShare: Equatable, Sendable {
    public let lines: AmountLines
    public let approximate: Bool
}
