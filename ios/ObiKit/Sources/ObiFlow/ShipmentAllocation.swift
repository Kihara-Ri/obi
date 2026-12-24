// 运输费用的合计和每张分摊预览，只用于表单提示，入账以服务端为准。对照 web/src/forms/{ShipForm,ShipmentEditForm,JoinShipmentForm}.tsx。
import Foundation
import ObiCore

extension ShipmentDraft {
    var hasPacking: Bool { (Self.amount(packing) ?? 0) != 0 }
    var hasDuty: Bool { (Self.amount(duty) ?? 0) != 0 }

    /// 三项折人民币后的合计。缺运费或缺汇率时为空。
    func estimate(rate: Decimal?) -> Decimal? {
        func convert(_ text: String, _ unit: Currency) -> Decimal? {
            guard let amount = Self.amount(text) else { return nil }
            if amount == 0 { return 0 }
            return unit == .cny ? Self.rounded(amount, scale: 2) : rate.map { Self.rounded(amount * $0 / 100, scale: 2) }
        }
        guard let a = convert(cost, currency), let b = convert(packingWire, packingCurrency),
              let c = convert(duty, dutyCurrency) else { return nil }
        return a + b + c
    }

    /// 折算前按原币逐项列出。
    fileprivate var originals: String {
        func text(_ value: String, _ unit: Currency) -> String { value + (unit == .jpy ? " 円" : " 元") }
        return [text(cost, currency), hasPacking ? text(packing, packingCurrency) : "",
                hasDuty ? text(duty, dutyCurrency) : ""].filter { !$0.isEmpty }.joined(separator: " + ")
    }
}

/// 打包表单底部的两行预览。
public struct ShipmentCreationPreview: Equatable, Sendable {
    public let title: String
    public let detail: String
}

extension ShipFormModel {
    /// 汇率未知时列出原币，折算后给出每张分摊。
    public var creationPreview: ShipmentCreationPreview {
        let total = draft.estimate(rate: quote?.rate?.decimal)
        let name = draft.hasDuty || draft.hasPacking ? "运输合计" : "运费"
        let amount = total.map(shipmentYuan) ?? (draft.cost.isEmpty ? "待填" : draft.originals)
        let detail: String
        if quote?.status == "future" { detail = "折算后按张数均摊到成本。" }
        else if let total, !ids.isEmpty {
            let kind = draft.hasDuty ? "运输费用" : draft.hasPacking ? "运费与打包费" : "运费"
            detail = total == 0 ? "未填运费则不增加成本。"
                : "\(kind)均摊到每张成本：+\(shipmentYuan(total / Decimal(ids.count)))，签收前可撤销或修改。"
        } else { detail = "待费用确定后按张数分摊。" }
        return .init(title: "\(ids.count) 张 · \(name) \(amount)", detail: detail)
    }
}

extension ShipmentEditModel {
    private var stored: Decimal? { shipment.bookedFreight }

    /// 每张成本修改前后的对比，或当前每张的分摊。
    public var allocationLine: String {
        guard let stored, quote?.status != "future", let size = shipment.items?.count, size > 0 else {
            return "折算后按张数均摊到成本。"
        }
        let before = shipmentYuan(stored / Decimal(size))
        let moved = !added.isEmpty || !removed.isEmpty
        if moved || reprices, count > 0, let total = reprices ? bookedOrEstimated : stored {
            return "\(reprices ? "重算运输费用后" : "运输费用总额不变，重新平摊")：每张 \(before) → "
                + "\(shipmentYuan(total / Decimal(count)))，保存后各张成本随之调整。"
        }
        return "修改运费、打包费、关税或日元发货日期会重算成本分摊（当前每张 \(before)）。"
    }
}

extension Shipment {
    /// 已折算的运输合计，等汇率时为空。
    var bookedFreight: Decimal? {
        guard json["ratePending"]?.boolValue != true else { return nil }
        return (cost?.decimal ?? 0) + (packing?.decimal ?? 0) + (json["duty"]?.moneyValue?.decimal ?? 0)
    }
}

extension ShipmentPresentation {
    /// 选包裹时的说明行。
    public var joinDetail: String {
        [shipped, "\(count) 张", "运输合计 " + (shipment.bookedFreight.map(shipmentYuan) ?? "待折算")]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// 加入后每张的分摊变化，总额不变。
    public func joinAllocation(adding extra: Int) -> String {
        guard let total = shipment.bookedFreight, count + extra > 0 else { return "折算后按张数均摊到成本。" }
        let name = dutyLines != nil ? "运输总额" : hasPacking ? "运费与打包费总额" : "总运费"
        let before = count > 0 ? shipmentYuan(total / Decimal(count)) : "—"
        return "\(name)不变，重新平摊：每张 \(before) → \(shipmentYuan(total / Decimal(count + extra)))。"
    }
}
