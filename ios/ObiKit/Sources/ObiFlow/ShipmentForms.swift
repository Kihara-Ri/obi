// 打包和编辑的可观察表单，对照 web/src/forms/{ShipForm,ShipmentEditForm,shipShared}.tsx。
import Foundation
import ObiCore
import Observation

/// 「打包运输」的草稿与本地校验，可离线生成请求。
@MainActor @Observable
public final class ShipFormModel {
    /// 当前表单字段，换币种或金额时可调用草稿的输入规则。
    public var draft: ShipmentDraft {
        didSet { if Self.rateDate(oldValue) != rateDate { preview.clear() } }
    }
    /// 由库存选择传入的副本 ID。
    public let ids: [String]
    private let preview = ShipmentRatePreview()

    /// 建立打包表单，调用方可沿用上一次选择的币种。
    public init(ids: [String], draft: ShipmentDraft = .init()) {
        self.ids = ids
        self.draft = draft
    }

    /// 当前草稿所需的报价日期，可用作界面任务标识。
    public var rateDate: String? { Self.rateDate(draft) }

    /// 已取回的同日报价。
    public var quote: ShipmentRateQuote? { preview.quote }

    /// 在报价日期或联网状态变化时刷新，过期响应会被丢弃。
    public func refreshRate(using service: ShipmentRateService, online: Bool) async {
        await preview.reload(date: rateDate, online: online, service: service)
    }

    /// 只在联网编辑时提供折合成本提示，入队摘要不含预估。
    public func rateLine(online: Bool) -> String? { draft.rateLine(preview, online: online) }

    /// 校验并生成可入队的创建请求。
    public func save() throws -> FlowRequest { try FlowPayload.createShipment(ids: ids, draft: draft) }

    private static func rateDate(_ draft: ShipmentDraft) -> String? { draft.needsJPYRate ? draft.date : nil }
}

/// 「编辑包裹」的草稿、成员选择与变更检测。
@MainActor @Observable
public final class ShipmentEditModel {
    /// 编辑前的包裹。
    public let shipment: Shipment
    /// 编辑前的草稿，用于只提交修改过的金额字段。
    public let original: ShipmentDraft
    /// 当前表单字段。
    public var draft: ShipmentDraft {
        didSet { if rateDate(for: oldValue) != rateDate { preview.clear() } }
    }
    /// 按勾选顺序加入的副本。
    public private(set) var added: [String] = []
    /// 按勾选顺序移出的副本。
    public private(set) var removed: [String] = []
    /// 是否展开候选副本。
    public var isPicking = false
    private let preview = ShipmentRatePreview()

    /// 从服务器的原币填写值建立草稿，保留旧包裹的运输方式。
    public init(shipment: Shipment) {
        self.shipment = shipment
        original = ShipmentDraft(shipment: shipment)
        draft = original
    }

    /// 包裹是否允许增减副本。
    public var canEditMembers: Bool { shipment.status == "transit" }
    /// 保存后的副本数。
    public var count: Int { (shipment.items?.count ?? 0) - removed.count + added.count }
    /// 字段或成员是否有改动，恢复原值后归为未改动。
    public var isEdited: Bool { draft != original || !added.isEmpty || !removed.isEmpty }
    /// 与网页保存按钮的变更和副本数条件一致。
    public var canSubmit: Bool { shipment.id != nil && shipment.status != "cancelled" && isEdited && count > 0 }
    /// 金额或币种改动，或日元包裹改日期，均由服务器重算。
    public var reprices: Bool { reprices(draft) }
    /// 当前草稿所需的报价日期，可用作界面任务标识。
    public var rateDate: String? { rateDate(for: draft) }
    /// 重算时的预览报价，其他时候读取已入账的报价。
    public var quote: ShipmentRateQuote? {
        reprices && !keepsYen(draft) ? preview.quote : shipment.json["rateQuote"].flatMap(ShipmentRateQuote.init)
    }

    /// 从最新副本中取海外库存候选，保持账本顺序。
    public func candidates(in records: [Record]) -> [Record] {
        guard canEditMembers else { return [] }
        return records.filter { $0.status == .overseas }
    }

    /// 切换选中要加入的海外库存。
    public func toggleAdd(_ record: Record) {
        guard canEditMembers, let id = record.id else { return }
        if let index = added.firstIndex(of: id) { added.remove(at: index) }
        else if record.status == .overseas, !contains(id) { added.append(id) }
    }

    /// 切换移出或保留包内副本。
    public func toggleRemove(id: String) {
        guard canEditMembers, contains(id) else { return }
        if let index = removed.firstIndex(of: id) { removed.remove(at: index) }
        else { removed.append(id) }
    }

    /// 保留同款成员数，移除确定的实际副本 ID。
    public func setKeptQuantity(_ quantity: Int, members: [String]) {
        guard canEditMembers else { return }
        let eligible = members.filter(contains)
        removed = resized(removed, members: eligible, quantity: eligible.count - quantity)
    }

    /// 从海外候选中选指定数量，仍将各自 ID 传给运输事务。
    public func setAddedQuantity(_ quantity: Int, records: [Record]) {
        guard canEditMembers else { return }
        let eligible = records.filter { $0.status == .overseas }.compactMap(\.id).filter { !contains($0) }
        added = resized(added, members: eligible, quantity: quantity)
    }

    private func resized(_ values: [String], members: [String], quantity: Int) -> [String] {
        let group = Set(members)
        let n = max(0, min(quantity, group.count))
        let kept = Set(values.filter(group.contains).prefix(n))
        var selected = kept
        var output = values.filter { !group.contains($0) || kept.contains($0) }
        for id in members where selected.count < n {
            if selected.insert(id).inserted { output.append(id) }
        }
        return output
    }

    /// 重算所需报价变化时刷新，过期响应会被丢弃。
    public func refreshRate(using service: ShipmentRateService, online: Bool) async {
        await preview.reload(date: rateDate, online: online, service: service)
    }

    /// 只预览需要重算的草稿。未改金额时显示服务端已记录的折合成本。
    public func rateLine(online: Bool) -> String? {
        guard draft.currency == .jpy || draft.needsJPYRate else { return nil }
        if shipment.json["ratePending"]?.boolValue == true, draft.date == shipment.date, draft.needsJPYRate,
           quote?.rate == nil || (quote?.provisional == true && quote?.quoteDate != draft.date) {
            return "已记日元，待发货日汇率公布后自动折算"
        }
        if reprices && keepsYen(draft) {
            return bookedOrEstimated.map { "折合成本 " + shipmentYuan($0) + (quote.map { " · " + $0.text } ?? "") }
        }
        if reprices { return draft.rateLine(preview, online: online) }
        guard let stored = shipment.cost else { return nil }
        let amount = shipmentYuan(stored.decimal + (shipment.packing?.decimal ?? 0) + (shipment.json["duty"]?.moneyValue?.decimal ?? 0))
        guard let quote else { return "已记录折合成本 " + amount }
        return "折合成本 " + amount + " · " + quote.text
    }

    /// 重算后的合计。日元原价和日期没动时沿用已入账的折算。
    var bookedOrEstimated: Decimal? {
        guard keepsYen(draft) else { return draft.estimate(rate: quote?.rate?.decimal) }
        func value(_ text: String, _ unit: Currency, _ booked: Money?) -> Decimal? {
            guard let raw = ShipmentDraft.amount(text) else { return nil }
            return unit == .jpy && raw != 0 ? booked?.decimal : raw
        }
        guard let a = value(draft.cost, draft.currency, shipment.cost),
              let b = value(draft.packingWire, draft.packingCurrency, shipment.packing),
              let c = value(draft.duty, draft.dutyCurrency, shipment.json["duty"]?.moneyValue) else { return nil }
        return a + b + c
    }

    /// 生成编辑请求。空包、无改动或已撤销的包裹不可保存。
    public func save() throws -> FlowRequest {
        guard let id = shipment.id, shipment.status != "cancelled" else {
            throw FlowValidationError(.shipment, "已撤销的包裹不能修改")
        }
        guard isEdited else { throw FlowValidationError(.shipment, "没有修改") }
        guard count > 0 else {
            throw FlowValidationError(.copies, "包裹至少留一张专辑；要清空请撤销这个包裹")
        }
        return try FlowPayload.editShipment(id: id, draft: draft, original: original, add: added, remove: removed)
    }

    private func reprices(_ value: ShipmentDraft) -> Bool {
        value.moneyDiffers(from: original) || value.needsJPYRate && value.date != original.date
    }

    private func keepsYen(_ value: ShipmentDraft) -> Bool {
        guard shipment.json["ratePending"]?.boolValue != true, value.date == original.date else { return false }
        func unchanged(_ text: String, _ unit: Currency, _ old: String, _ oldUnit: Currency) -> Bool {
            unit != .jpy || ShipmentDraft.amount(text) == 0 ||
                (oldUnit == .jpy && ShipmentDraft.amount(text) == ShipmentDraft.amount(old))
        }
        return unchanged(value.cost, value.currency, original.cost, original.currency)
            && unchanged(value.packingWire, value.packingCurrency, original.packingWire, original.packingCurrency)
            && unchanged(value.duty, value.dutyCurrency, original.duty, original.dutyCurrency)
    }

    private func rateDate(for value: ShipmentDraft) -> String? {
        reprices(value) && value.needsJPYRate && !keepsYen(value) ? value.date : nil
    }

    private func contains(_ id: String) -> Bool { shipment.items?.contains { $0.recordId == id } == true }
}
