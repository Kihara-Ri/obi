// 运输与库存命令，对照 web/src/forms/{ShipForm,ShipmentEditForm,ConfirmForm,shared} 和 server/routes.py。
import Foundation
import ObiCore

/// 可直接交给 LedgerModel.enqueue 的路径、稳定正文与操作摘要。
public typealias FlowRequest = (path: String, body: Data, summary: String)

/// 运输表单的本地校验提示。
public struct FlowValidationError: LocalizedError, Equatable, Sendable {
    /// 表单字段，用于定位输入。
    public enum Field: Sendable {
        /// 运输方式。
        case method
        /// 发货或签收日期。
        case date
        /// 运费。
        case cost
        /// 打包费。
        case packing
        /// 选中的副本。
        case copies
        /// 包裹。
        case shipment
    }

    /// 发生问题的字段。
    public let field: Field
    /// 与网页字段反馈或服务端一致的提示。
    public let message: String
    /// 可直接显示的本地化错误。
    public var errorDescription: String? { message }

    init(_ field: Field, _ message: String) {
        self.field = field
        self.message = message
    }
}

/// 生成网页同形的流转写入。批次、分摊和撤销复核由服务端处理。
public enum FlowPayload {
    /// 打包运输。ids 按界面选择顺序传递。
    public static func createShipment(ids: [String], draft: ShipmentDraft) throws -> FlowRequest {
        guard !ids.isEmpty else { throw FlowValidationError(.copies, "请选择要运输的专辑") }
        try draft.validate()
        return try request("/api/shipments", "打包运输", draft.metadata + draft.money + [idList("ids", ids)])
    }

    /// 将海外库存加入已有包裹，对应 JoinShipmentForm 的仅 add 正文。
    public static func joinShipment(id: String, add: [String]) throws -> FlowRequest {
        guard !add.isEmpty else { throw FlowValidationError(.copies, "请先选择专辑") }
        return try request("/api/shipment-update", "加入已有包裹", [.init("id", .string(id)), idList("add", add)])
    }

    /// 保存编辑表单，金额三字段随修改成组提交，空的增减数组省略。
    public static func editShipment(
        id: String, draft: ShipmentDraft, original: ShipmentDraft, add: [String] = [], remove: [String] = []
    ) throws -> FlowRequest {
        try draft.validate()
        var fields: [JSONMember] = [.init("id", .string(id))] + draft.metadata
        if draft.moneyDiffers(from: original) { fields += draft.money }
        if !remove.isEmpty { fields.append(idList("remove", remove)) }
        if !add.isEmpty { fields.append(idList("add", add)) }
        return try request("/api/shipment-update", "编辑包裹", fields)
    }

    /// 确认签收，以选中的当地日历日期发送。
    public static func arrive(id: String, date: String) throws -> FlowRequest {
        try FlowDay.validate(date, name: "签收日期")
        return try shipmentAction("arrive", id, "确认签收", date: date)
    }

    /// 回滚签收。
    public static func undoArrival(id: String) throws -> FlowRequest {
        try shipmentAction("undo_arrive", id, "回滚签收")
    }

    /// 撤销运输。
    public static func cancelShipment(id: String) throws -> FlowRequest {
        try shipmentAction("cancel", id, "撤销运输")
    }

    /// 手动把一张海外库存调到国内。
    public static func toDomestic(id: String) throws -> FlowRequest {
        try bulk("to_domestic", [id], "调到国内")
    }

    /// 撤销手动调到国内。
    public static func undoToDomestic(id: String) throws -> FlowRequest {
        try bulk("undo_to_domestic", [id], "撤销调到国内")
    }

    /// 将单张或选中副本调回海外。
    public static func toOverseas(ids: [String]) throws -> FlowRequest {
        try bulk("to_overseas", ids, "调回海外")
    }

    /// 撤销调回海外，原样发送该次操作的副本 ID。
    public static func undoToOverseas(ids: [String]) throws -> FlowRequest {
        try bulk("undo_to_overseas", ids, "撤销调回海外")
    }

    /// 将单张或选中副本移入回收站。
    public static func moveToTrash(ids: [String]) throws -> FlowRequest {
        try bulk("delete", ids, "移入回收站")
    }

    /// 恢复回收站副本。
    public static func restore(id: String) throws -> FlowRequest {
        try bulk("restore", [id], "恢复专辑")
    }

    private static func shipmentAction(
        _ action: String, _ id: String, _ summary: String, date: String? = nil
    ) throws -> FlowRequest {
        var fields = [JSONMember("id", .string(id)), JSONMember("action", .string(action))]
        if let date { fields.append(.init("date", .string(date))) }
        return try request("/api/shipment-action", summary, fields)
    }

    private static func bulk(_ action: String, _ ids: [String], _ summary: String) throws -> FlowRequest {
        guard !ids.isEmpty else { throw FlowValidationError(.copies, "请先选择专辑") }
        return try request("/api/bulk", summary, [.init("action", .string(action)), idList("ids", ids)])
    }

    private static func idList(_ key: String, _ ids: [String]) -> JSONMember {
        .init(key, .array(ids.map(JSONValue.string)))
    }

    private static func request(_ path: String, _ summary: String, _ fields: [JSONMember]) throws -> FlowRequest {
        (path, try JSONValue.object(fields.sorted { $0.key < $1.key }).encoded(), summary)
    }
}
