// 运输只读数据和栈展开状态，对照 web/src/pages/{TransitPage,ShipmentCard,ShipmentDrawer}.tsx。
import Foundation
import ObiCore

/// 在途页的服务器金额汇总。
public struct TransitSummary: Equatable, Sendable {
    /// 在途包裹数。
    public let shipmentCount: Int
    /// 包裹中副本数。
    public let copyCount: Int
    /// 在途包裹的人民币运费合计。
    public let freight: Decimal?
    /// 在途包裹的人民币打包费合计，旧包裹无打包费字段时按零项处理。
    public let packing: Decimal?
    /// 按服务器两项合计相加，无法取得完整金额时为 nil。
    public let duty: Decimal
    public var total: Decimal? { freight.flatMap { fee in packing.map { fee + $0 + duty } } }
    /// 网页页首显示的费用项目。
    public let pending: Bool
    public let includesPacking: Bool
    public var feeLabel: String { duty != 0 ? "运输费用" : includesPacking ? "运费+打包" : "运费" }
}

/// 包内副本及服务端提供的逐张分摊。
public struct ShipmentCopy: Equatable, Sendable {
    /// 对应库存副本。
    public let record: Record
    /// 服务器明细，保留独立的运费、打包费与原币字段。
    public let item: ShipmentItem
    /// 卡片显示的人民币运费加打包费。
    public var total: Decimal? {
        item.fee.flatMap { fee in packingAmount(item.packing, field: item.json["packing"]).map { fee.decimal + $0 + (item.json["duty"]?.moneyValue?.decimal ?? 0) } }
    }
    /// 日元包裹的原币运费加打包费由调用方按币种展示。
    public var totalOriginal: Decimal? {
        item.feeOriginal.flatMap { fee in
            packingAmount(item.packingOriginal, field: item.json["packingOriginal"]).map { fee.decimal + $0 + (item.json["dutyOriginal"]?.moneyValue?.decimal ?? 0) }
        }
    }
}

/// 运输包裹与副本的只读投影。
public struct ShipmentReadModel: Sendable {
    /// 包裹卡片可执行的动作，批次详情沿用同一规则。
    public enum CardAction: Hashable, Sendable {
        /// 确认签收。
        case arrive
        /// 编辑包裹。
        case edit
        /// 打印标签。
        case labels
        /// 撤销运输。
        case cancel
        /// 回滚签收。
        case undoArrival
    }

    private let shipments: [Shipment]
    private let byID: [String: Record]
    private let circulation: Bool

    /// 读取本地副本的三张表，保留服务器行序。
    public init(snapshot: LedgerSnapshot) {
        shipments = snapshot.shipments.map(Shipment.init)
        byID = Dictionary(snapshot.records.compactMap { json in
            json["id"]?.stringValue.map { ($0, Record(json)) }
        }, uniquingKeysWith: { first, _ in first })
        circulation = snapshot.modules.flatMap { Modules($0).circulation } ?? true
    }

    /// 在途包裹按发货日期从旧到新，同日按录入时间。
    public var inTransit: [Shipment] {
        joinCandidates.sorted {
            ($0.date ?? "", $0.createdAt ?? "") < ($1.date ?? "", $1.createdAt ?? "")
        }
    }

    /// 最近六批已签收的包裹，按签收日期从新到旧。
    public var recentlyArrived: [Shipment] {
        Array(shipments.filter { $0.status == "arrived" }
            .sorted { ($0.arrivedDate ?? "") > ($1.arrivedDate ?? "") }.prefix(6))
    }

    /// 加入包裹表单的选项，沿用服务器行序。
    public var joinCandidates: [Shipment] { shipments.filter { $0.status == "transit" } }

    /// 只有一个在途包裹时自动从该项开始。
    public var defaultJoinID: String? {
        let candidates = joinCandidates
        return candidates.count == 1 ? candidates.first?.id : nil
    }

    /// 根据包裹状态及批次号返回卡片动作，顺序与网页一致。
    public func cardActions(for shipment: Shipment) -> [CardAction] {
        switch shipment.status {
        case "transit":
            let hasBatch = shipment.batch.map { !$0.isEmpty } ?? false
            return hasBatch ? [.arrive, .edit, .labels, .cancel] : [.arrive, .edit, .cancel]
        case "arrived": return [.undoArrival]
        default: return []
        }
    }

    /// 在途页首汇总，只加总服务器已有的人民币金额。
    public var summary: TransitSummary {
        let active = joinCandidates
        return .init(shipmentCount: active.count, copyCount: active.reduce(0) { $0 + ($1.items?.count ?? 0) },
                     freight: sum(active.map { $0.cost?.decimal }),
                     packing: sum(active.map { packingAmount($0.packing, field: $0.json["packing"]) }),
                     duty: active.reduce(Decimal.zero) { $0 + ($1.json["duty"]?.moneyValue?.decimal ?? 0) },
                     pending: active.contains { $0.json["ratePending"]?.boolValue == true },
                     includesPacking: active.contains { ($0.packing ?? $0.packingOriginal)?.decimal ?? 0 != 0 })
    }

    /// 读取最近和历史关联批次，遵循流转模块开关。
    public func shipment(for record: Record) -> Shipment? {
        guard circulation, let id = record.shipmentId else { return nil }
        return shipments.first { $0.id == id && $0.status != "cancelled" }
    }

    /// 运输详情读取最新的包裹，关闭流转时隐藏入口。
    public func shipment(id: String) -> Shipment? {
        guard circulation else { return nil }
        return shipments.first { $0.id == id }
    }

    /// 按选择顺序读取副本。
    public func records(withIDs ids: [String]) -> [Record] { ids.compactMap { byID[$0] } }

    /// 依包裹服务器的明细顺序配对副本与分摊，跳过失效副本引用。
    public func copies(in shipment: Shipment) -> [ShipmentCopy] {
        (shipment.items ?? []).compactMap { item in
            guard let id = item.recordId, let record = byID[id] else { return nil }
            return ShipmentCopy(record: record, item: item)
        }
    }

    /// 历史签收平均天数，对照 web/src/core/ledger.ts avgTransitDays。
    public var averageTransitDays: Int? {
        let days = shipments.filter { $0.status == "arrived" }
            .compactMap { FlowDay.days(from: $0.date, to: $0.arrivedDate) }.filter { $0 >= 0 }
        guard !days.isEmpty else { return nil }
        return (days.reduce(0, +) + days.count / 2) / days.count
    }

    /// 当前在途的日历天数。
    public func daysInTransit(_ shipment: Shipment, today: String = FlowDay.today()) -> Int {
        max(0, FlowDay.days(from: shipment.date, to: today) ?? 0)
    }

    private func sum(_ values: [Decimal?]) -> Decimal? {
        values.reduce(Decimal(0) as Decimal?) { result, item in
            result.flatMap { subtotal in item.map { subtotal + $0 } }
        }
    }
}

private func packingAmount(_ money: Money?, field: JSONValue?) -> Decimal? {
    field == nil ? 0 : money?.decimal
}

/// 包裹栈默认收起，批次详情可以默认展开。
public struct ShipmentStackState: Equatable, Sendable {
    /// 是否展示副本列表。
    public private(set) var expanded: Bool

    /// 列表与批次详情各自持有自己的展开状态。
    public init(expanded: Bool = false) { self.expanded = expanded }

    /// 展开或收起。
    public mutating func toggle() { expanded.toggle() }

    /// 栈预览显示的前五张副本。
    public func preview(in copies: [ShipmentCopy]) -> ArraySlice<ShipmentCopy> { copies.prefix(5) }

    /// 栈预览未显示的副本数。
    public func remaining(in copies: [ShipmentCopy]) -> Int { max(0, copies.count - 5) }
}
