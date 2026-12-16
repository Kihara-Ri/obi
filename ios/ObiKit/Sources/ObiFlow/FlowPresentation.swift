// 流转确认、批次行与移库回执投影，对照 ShipmentCard.tsx、ShipmentDrawer.tsx、ConfirmForm.tsx、FlowSection.tsx。
import Foundation
import ObiCore

/// 系统日期选择器使用当地日历日，不经过 UTC 转换。
public extension FlowDay {
    static func pickerDate(_ value: String, timeZone: TimeZone = .current) -> Date? {
        guard (try? validate(value, name: "日期")) != nil else { return nil }
        let parts = value.split(separator: "-").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }
}

public enum ShipmentConfirmation: String, Identifiable, Sendable {
    case arrive, undoArrival, cancel

    public var id: Self { self }

    public var title: String {
        switch self {
        case .arrive: "确认签收"
        case .undoArrival: "回滚签收"
        case .cancel: "撤销运输"
        }
    }

    public func message(count: Int) -> String {
        switch self {
        case .arrive: "整包 \(count) 张专辑转入国内库存。"
        case .undoArrival: "这批专辑将退回「海外在途」，签收日期清空。"
        case .cancel: "包裹取消，专辑退回「海外库存」，运费分摊从成本中扣回。"
        }
    }

    public func request(shipmentID: String, date: String) throws -> FlowRequest {
        switch self {
        case .arrive: try FlowPayload.arrive(id: shipmentID, date: date)
        case .undoArrival: try FlowPayload.undoArrival(id: shipmentID)
        case .cancel: try FlowPayload.cancelShipment(id: shipmentID)
        }
    }
}

public extension ShipmentReadModel.CardAction {
    var label: String {
        switch self {
        case .arrive: ShipmentConfirmation.arrive.title
        case .edit: "编辑"
        case .labels: "标签"
        case .cancel: ShipmentConfirmation.cancel.title
        case .undoArrival: ShipmentConfirmation.undoArrival.title
        }
    }
}

public struct ShipmentPresentation: Equatable, Sendable {
    public let shipment: Shipment

    public init(_ shipment: Shipment) { self.shipment = shipment }

    public var count: Int { shipment.items?.count ?? 0 }
    public var method: String { shipment.method ?? "包裹" }
    public var batch: String? { shipment.batch.flatMap { $0.isEmpty ? nil : "批次 \($0)" } }
    public var shipped: String? { shipment.date.map { "\($0) 发货" } }
    public var entryDate: String? {
        if shipment.status == "arrived" { return shipment.arrivedDate }
        return shipment.date.map { "\($0.dropFirst(5)) 发货" }
    }
    public var entryTitle: String { shipment.status == "arrived" ? "运回" : "在途" }
    public var freight: String { amount(shipment.cost?.decimal, shipment.costOriginal?.decimal) }
    public var hasPacking: Bool { (shipment.packing ?? shipment.packingOriginal).map { $0.decimal != 0 } ?? false }
    public var packing: String? {
        hasPacking ? amount(shipment.packing?.decimal, shipment.packingOriginal?.decimal) : nil
    }
    public var shareTitle: String { hasPacking ? "运费+打包分摊" : "运费分摊" }

    public func share(_ copy: ShipmentCopy) -> String { amount(copy.total, copy.totalOriginal) }

    /// 包裹头部的运费金额：主行为原币（日元）或人民币，副行为折合人民币。
    public var freightLines: AmountLines { lines(shipment.cost?.decimal, shipment.costOriginal?.decimal) }

    /// 包裹头部的打包金额，没有打包费时为空。
    public var packingLines: AmountLines? {
        hasPacking ? lines(shipment.packing?.decimal, shipment.packingOriginal?.decimal) : nil
    }

    public func status(days: Int) -> String {
        if shipment.status == "cancelled" { return "已撤销" }
        if shipment.status == "arrived" {
            if let date = shipment.arrivedDate { return "已签收 \(date)" }
            return "已签收"
        }
        return "在途 \(days) 天"
    }

    /// 每张分摊取服务器逐张明细（运费加打包），不在手机端做除法。
    /// 分摊有尾差时取出现最多的一档并标为约数；任一张缺分摊时主金额显示「待补」。
    public func perCopy(_ copies: [ShipmentCopy]) -> PerCopyShare? {
        guard !copies.isEmpty else { return nil }
        let all = copies.map { lines($0.total, $0.totalOriginal) }
        let counts = Dictionary(all.map { ($0, 1) }, uniquingKeysWith: +)
        let common = all.max { (counts[$0] ?? 0) < (counts[$1] ?? 0) } ?? all[0]
        return PerCopyShare(lines: common, approximate: counts.count > 1)
    }

    private func lines(_ cny: Decimal?, _ original: Decimal?) -> AmountLines {
        let yuan = cny.map(shipmentYuan) ?? "待补"
        guard shipment.currency == .jpy, let original else { return .init(main: yuan, converted: nil) }
        return .init(main: original.formatted(.number.precision(.fractionLength(0))) + " 円", converted: cny == nil ? "待折算" : "≈" + yuan)
    }

    private func amount(_ cny: Decimal?, _ original: Decimal?) -> String {
        let yuan = cny.map(shipmentYuan) ?? "待补"
        guard shipment.currency == .jpy, let original else { return yuan }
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

/// 只在服务端审计与当前副本版本吻合时显示移库撤销。
public struct InventoryMoveReceipt: Equatable, Sendable {
    public let destination: InventoryShelf
    public let ids: [String]
    private let revisions: [String: Int]
    private let previousAuditID: Int

    public init(destination: InventoryShelf, ids: [String], snapshot: LedgerSnapshot) {
        self.destination = destination
        self.ids = ids
        revisions = Self.revisions(in: snapshot, ids: ids)
        previousAuditID = snapshot.audit.compactMap { AuditEntry($0).id }.max() ?? 0
    }

    public var action: String { destination == .domestic ? "to_domestic" : "to_overseas" }
    public var success: String { destination == .domestic ? "已标为国内库存" : "已调回海外" }

    public func allowsUndo(in snapshot: LedgerSnapshot) -> Bool {
        let status: RecordStatus = destination == .domestic ? .domestic : .overseas
        let after = Self.revisions(in: snapshot, ids: ids, status: status)
        let audit = snapshot.audit.map(AuditEntry.init).filter {
            $0.action == action && ($0.id ?? 0) > previousAuditID
        }.compactMap { entry in
            entry.data.flatMap { try? JSONValue(data: Data($0.utf8)) }
        }
        guard !ids.isEmpty, ids.allSatisfy({ id in
            guard let before = revisions[id], before < Int.max else { return false }
            return after[id] == before + 1
        }) else { return false }
        // 同步最多带最近 100 条审计。大批量事务按请求顺序写入，检查仍在窗口里的连续尾部。
        let window = 100
        let expected = ids.suffix(window)
        guard audit.count >= expected.count else { return false }
        return zip(expected, audit.suffix(expected.count)).allSatisfy { id, entry in
            entry["id"]?.stringValue == id && entry["before"]?["revision"]?.intValue == revisions[id]
        }
    }

    public func undo() throws -> FlowRequest {
        if destination == .domestic, let id = ids.first { return try FlowPayload.undoToDomestic(id: id) }
        return try FlowPayload.undoToOverseas(ids: ids)
    }

    private static func revisions(in snapshot: LedgerSnapshot, ids: [String],
                                  status: RecordStatus? = nil) -> [String: Int] {
        let selected = Set(ids)
        return Dictionary(snapshot.records.map(Record.init).compactMap { record in
            guard let id = record.id, selected.contains(id), let revision = record.revision,
                  status == nil || record.status == status else { return nil }
            return (id, revision)
        }, uniquingKeysWith: { first, _ in first })
    }
}

public extension InventoryRecordFlow {
    static func position(_ status: RecordStatus?, circulation: Bool) -> String {
        switch status {
        case .overseas: circulation ? "海外库存" : "收藏中"
        case .domestic: circulation ? "国内库存" : "收藏中"
        case .transit: circulation ? "海外在途" : "收藏中"
        case .shipping: "售出中"
        case .sold: "已售出"
        case .trash: "回收站"
        case .other(let name): name
        case nil: "—"
        }
    }

    static func hint(_ status: RecordStatus?, circulation: Bool, trading: Bool) -> String? {
        switch status {
        case .transit where circulation: "在途中，由包裹决定；到「在途」页签收后变为国内库存。"
        case .shipping where trading: "已卖出、寄送中，由交易决定；到「售出中」处理。"
        case .sold where trading: "已售出，由交易决定；退货 / 退款在「交易」里处理。"
        default: nil
        }
    }
}

public extension ShipmentReadModel {
    func creationMessage(count: Int) -> String {
        let history = averageTransitDays.map { "，按往期平均约 \($0) 天签收" } ?? ""
        return "这 \(count) 张专辑打包为一趟运输，状态变为「海外在途」\(history)。"
    }

    func joinMessage(count: Int) -> String {
        "这 \(count) 张专辑并入所选在途包裹，状态变为「海外在途」。"
    }
}
