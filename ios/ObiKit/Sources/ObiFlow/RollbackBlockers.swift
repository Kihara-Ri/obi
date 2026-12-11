// 回滚阻挡预检和服务器错误，对照 web/src/forms/RollbackBlockers.tsx、web/src/pages/SaleDrawer.tsx 与 storage.py。
import Foundation
import ObiCore

/// 一个阻挡回滚的副本与可打开的详情。
public struct RollbackBlocker: Equatable, Sendable {
    /// 卡住列表的导航目标。
    public enum Destination: Equatable, Sendable {
        /// 副本详情 ID。
        case record(String)
        /// 售出中交易 ID。
        case sale(String)
    }

    /// 阻挡副本。
    public let record: Record
    /// 从原入口处理的跳转目标。
    public let destination: Destination
}

/// 回滚确认页使用的阻挡列表。
public struct RollbackBlockers: Equatable, Sendable {
    /// 当前能从账本确认的阻挡项，按包裹内顺序排列。
    public let entries: [RollbackBlocker]
    /// 包裹原始副本数。
    public let total: Int
    /// 服务器 400 中的原始提示，可来自待处理队列。
    public let serverMessage: String?

    /// 网页卡住列表最多显示五行。
    public var visibleEntries: ArraySlice<RollbackBlocker> { entries.prefix(5) }
    /// 列表是否需显示「等 N 张」。
    public var hasMore: Bool { entries.count > 5 }
    /// 当前账本能确认的解决提示，按网页顺序。
    public var fixes: [String] {
        let statuses = entries.compactMap(\.record.status)
        let options: [(RecordStatus, String)] = [
            (.shipping, "售出中：先给这笔售出登记退货，再回来回滚。"),
            (.sold, "已售出：已确认收货，不能再退货，这批只能保持签收。"),
            (.trash, "回收站：先在设置的回收站里恢复，再回来回滚。"),
            (.overseas, "海外库存：先在专辑详情「管理」里把位置改回国内库存，再回来回滚。"),
            (.transit, "海外在途：已装进另一批运输，先撤销那一批，再回来回滚。"),
        ]
        return options.compactMap { statuses.contains($0.0) ? $0.1 : nil }
    }

    /// 对指定包裹做预检，或在服务器拒绝后用刷新过的账本重建可跳转项。
    public init(shipmentID: String, snapshot: LedgerSnapshot, serverMessage: String? = nil) {
        self.serverMessage = serverMessage
        let read = ShipmentReadModel(snapshot: snapshot)
        guard let shipment = snapshot.shipments.map(Shipment.init).first(where: { $0.id == shipmentID }),
              shipment.status == "arrived" else {
            total = 0
            entries = []
            return
        }
        total = shipment.items?.count ?? 0
        let trading = snapshot.modules.flatMap { Modules($0).trading } ?? true
        let sales = trading ? snapshot.sales.map(Sale.init).filter { $0.status == "shipping" } : []
        entries = read.copies(in: shipment).compactMap { copy in
            let record = copy.record
            guard record.status != .domestic, let id = record.id else { return nil }
            if record.status == .shipping,
               let saleID = sales.first(where: { $0.items?.contains { $0.recordId == id } == true })?.id {
                return .init(record: record, destination: .sale(saleID))
            }
            return .init(record: record, destination: .record(id))
        }
    }

    /// 读取服务器拒绝正文。响应只含 error 文案，列表 ID 从快照获取。
    public init(shipmentID: String, snapshot: LedgerSnapshot, rejectionBody: Data) throws {
        let message = try JSONValue(data: rejectionBody)["error"]?.stringValue
        self.init(shipmentID: shipmentID, snapshot: snapshot, serverMessage: message)
    }
}
