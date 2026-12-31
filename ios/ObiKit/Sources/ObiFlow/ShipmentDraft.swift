// 共享运输表单字段、输入规则和历史回填，对照 web/src/forms/{shipShared,ShipmentEditForm,fields}.tsx。
import Foundation
import ObiCore

/// 运输方式选项，值用于请求，名称供界面绑定。
public struct ShipmentMethod: Equatable, Sendable {
    /// 接口值。
    public let value: String
    /// 下拉菜单显示名称。
    public let label: String

    init(_ value: String, _ label: String? = nil) {
        self.value = value
        self.label = (label ?? value).replacingOccurrences(of: " · ", with: "　")
    }

    /// 日本邮政选项。旧批次使用的列表外名称追加显示。
    public static func options(current: String = "") -> [Self] {
        let methods = [
            Self("EMS"), Self("国际航空信函", "国际航空信函（エアパケット）"),
            Self("小型包装物 · 航空"), Self("小型包装物 · SAL", "小型包装物 · SAL（停运）"),
            Self("小型包装物 · 船运"), Self("国际小包 · 航空"),
            Self("国际小包 · SAL", "国际小包 · SAL（停运）"), Self("国际小包 · 船运"),
        ]
        return current.isEmpty || methods.contains { $0.value == current } ? methods : methods + [Self(current)]
    }
}

/// 打包及编辑共用的原币种草稿，保留输入字符串。
public struct ShipmentDraft: Equatable, Sendable {
    /// 运输方式接口值。
    public var method: String
    /// YYYY-MM-DD 发货日期。
    public var date: String
    /// 运费与打包费共用的币种。
    public private(set) var currency: Currency
    /// 运费文字。
    public var cost: String
    /// 打包费文字，输入空值按 0 提交。
    public var packing: String
    public var packingUnit: Currency?
    public var packingCurrency: Currency { packingUnit ?? currency }
    public var dutyCurrency: Currency = .cny
    public var duty = "0"
    /// 包裹备注。
    public var note: String

    /// 建立草稿，打包时调用方可注入上次使用的币种。
    public init(method: String = "EMS", date: String = FlowDay.today(), currency: Currency = .jpy,
                cost: String = "", packing: String = "0", note: String = "") {
        self.method = method
        self.date = date
        self.currency = currency
        self.cost = cost
        self.packing = packing
        self.note = note
    }

    /// 编辑回填，旧包裹缺币种时沿用网页的人民币默认值。
    public init(shipment: Shipment) {
        let jpy = shipment.currency == .jpy
        let cost = jpy ? shipment.costOriginal.map { Self.roundedYen($0.original) } ?? shipment.cost?.original
            : shipment.cost?.original ?? shipment.costOriginal?.original
        let unit = shipment.json["packingCurrency"]?.currencyValue ?? shipment.currency ?? .cny
        let packing = unit == .jpy ? Self.roundedYen(shipment.packingOriginal?.original ?? "0")
            : shipment.packing?.original ?? shipment.packingOriginal?.original ?? "0"
        self.init(method: shipment.method ?? "", date: shipment.date ?? "", currency: shipment.currency ?? .cny,
                  cost: cost ?? "", packing: packing, note: shipment.note ?? "")
        packingUnit = shipment.json["packingCurrency"]?.currencyValue
        dutyCurrency = shipment.json["dutyCurrency"]?.currencyValue ?? .cny
        let raw = shipment.json["dutyOriginal"]?.stringValue ?? shipment.json["duty"]?.stringValue ?? "0"
        duty = dutyCurrency == .jpy ? Self.roundedYen(raw) : raw
    }

    /// 切换币种。切到日元时按网页规则取整。
    public mutating func switchCurrency(to currency: Currency) {
        if currency == .jpy {
            cost = Self.roundedYen(cost)
            if packingUnit == nil { packing = Self.roundedYen(packing) }
        }
        self.currency = currency
    }

    /// 写入金额输入。日元保留小数点前的数字，打包费清空即归零。
    public mutating func setAmount(_ text: String, field: AmountField) {
        let unit = field == .cost ? currency : field == .packing ? packingCurrency : dutyCurrency
        var value = unit == .jpy
            ? String(text.prefix { $0 != "." }.filter { "0123456789".contains($0) }) : text
        value = value.replacingOccurrences(of: #"^0+(?=[0-9])"#, with: "", options: .regularExpression)
        switch field {
        case .cost: cost = value
        case .duty: duty = value.isEmpty ? "0" : value
        case .packing: packing = value.isEmpty ? "0" : value
        }
    }

    /// 费用行。
    public enum AmountField: Sendable {
        /// 运费。
        case cost
        /// 打包费。
        case packing
        case duty
    }

    /// 检查字段，保留本地金额校验与服务端格式提示的文案。
    public func validate() throws {
        let name = method.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.unicodeScalars.count <= 50 else {
            throw FlowValidationError(.method, "请填写运输方式")
        }
        try FlowDay.validate(date, name: "发货日期")
        try validateAmount(cost, field: .cost, label: "运费")
        try validateAmount(packingWire, field: .packing, label: "打包费")
        try validateAmount(duty, field: .duty, label: "关税")
    }

    var metadata: [JSONMember] {
        [.init("method", .string(method)), .init("date", .string(date)), .init("note", .string(note))]
    }

    var money: [JSONMember] {
        var fields: [JSONMember] = [.init("currency", .string(currency.rawValue)), .init("cost", .string(cost)), .init("packing", .string(packingWire))]
        if packingUnit != nil { fields.append(.init("packingCurrency", .string(packingCurrency.rawValue))) }
        if duty != "0" || dutyCurrency == .jpy || packingUnit != nil {
            fields += [.init("duty", .string(duty)), .init("dutyCurrency", .string(dutyCurrency.rawValue))]
        }
        return fields
    }

    var packingWire: String { packing.isEmpty ? "0" : packing }

    func moneyDiffers(from original: Self) -> Bool {
        cost != original.cost || packing != original.packing || currency != original.currency
            || packingCurrency != original.packingCurrency || duty != original.duty || dutyCurrency != original.dutyCurrency
    }

    var needsJPYRate: Bool {
        currency == .jpy && !cost.isEmpty && Self.amount(cost) != 0
            || packingCurrency == .jpy && Self.amount(packingWire) != 0
            || dutyCurrency == .jpy && Self.amount(duty) != 0
    }

    static func amount(_ text: String) -> Decimal? {
        guard text.wholeMatch(of: /-?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?/) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), value.isFinite
        else { return nil }
        return value
    }

    private func validateAmount(_ value: String, field: FlowValidationError.Field, label: String) throws {
        guard !value.isEmpty else { throw FlowValidationError(field, "请填写此项") }
        guard let decimal = Self.amount(value) else { throw FlowValidationError(field, "请检查此项的输入") }
        guard decimal >= 0 else { throw FlowValidationError(field, "请输入不小于 0 的数值") }
        guard decimal <= 1_000_000_000 else { throw FlowValidationError(field, "\(label)必须在 0 到 10 亿之间") }
        // 日元输入时过滤小数，网页 step=any 允许历史回填原样保存。
        let unit = field == .cost ? currency : field == .packing ? packingCurrency : dutyCurrency
        guard unit == .jpy || Self.rounded(decimal, scale: 2) == decimal else {
            throw FlowValidationError(field, "请输入符合精度要求的数值")
        }
    }

    static func rounded(_ value: Decimal, scale: Int) -> Decimal {
        var value = value
        var result = Decimal()
        NSDecimalRound(&result, &value, scale, .plain)
        return result
    }

    private static func roundedYen(_ text: String) -> String {
        guard let value = amount(text) else { return text }
        return NSDecimalNumber(decimal: rounded(value, scale: 0)).stringValue
    }
}
