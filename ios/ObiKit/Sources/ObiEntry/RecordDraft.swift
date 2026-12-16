// 对照 web/src/forms/record/context.ts 与 RecordForm.tsx 的新增表单字段及默认值。
import Foundation
import ObiCore

/// 本次录入使用的模块开关。
public struct EntryModules: Codable, Equatable, Sendable {
    /// 启用购入记录。
    public let acquisition: Bool
    /// 启用跨境流通。
    public let circulation: Bool

    /// 创建开关。
    public init(acquisition: Bool, circulation: Bool) {
        self.acquisition = acquisition
        self.circulation = circulation
    }

    /// 从服务器同步的设置读取开关。
    public init(_ modules: Modules) {
        self.init(acquisition: modules.acquisition ?? true, circulation: modules.circulation ?? true)
    }
}

/// 与网页 RecordValues 对齐的新增副本草稿。
public struct RecordDraft: Codable, Equatable, Sendable {
    /// 专辑名。
    public var title = ""
    /// 艺人。
    public var artist = ""
    /// 买入金额，空串表示未填。
    public var price = ""
    /// 本地日历买入日期。
    public var date = ""
    /// 付款币种。
    public var currency: Currency = .jpy
    /// 购买渠道。
    public var location = ""
    /// 买入运费。
    public var buyPostage = "0"
    /// 买入优惠。
    public var coupon = "0"
    /// 杂费。
    public var fees = "0"
    /// 实物包装名。
    public var version = ""
    /// 包装资料及照片绑定。
    public var packaging: JSONValue?
    /// 日版 / 外版归类。
    public var pressing = ""
    /// 实物侧标。
    public var obi = ""
    /// 副本备注。
    public var note = ""
    /// 专辑共享备注。
    public var noteAlbum = ""
    /// 存放位置。
    public var storage = ""
    /// 入库位置。
    public var status = ""
    /// 资料库发行资料及实物观察。
    public var releaseInfo: JSONValue = .object([])
    /// 黑胶规格。
    public var vinyl: JSONValue?
    /// 服务端暂存封面引用。
    public var cover: String?
    /// 封面来源资料。
    public var coverSource: JSONValue?

    /// 创建空白草稿。
    public init() {}

    init(modules: EntryModules, defaults: UserDefaults, now: Date) {
        currency = defaults.string(forKey: EntryPreferences.currency).flatMap(Currency.init(rawValue:))
            ?? (modules.circulation ? .jpy : .cny)
        status = Self.defaultStatus(modules: modules, currency: currency)
        if modules.acquisition {
            date = Self.today(now)
            location = defaults.string(forKey: EntryPreferences.location) ?? ""
        }
    }

    static func defaultStatus(modules: EntryModules, currency: Currency) -> String {
        !modules.circulation || currency == .cny ? "domestic" : "overseas"
    }

    private static func today(_ now: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.timeZone = .current
        format.dateFormat = "yyyy-MM-dd"
        return format.string(from: now)
    }
}

enum EntryPreferences {
    static let location = "obi.entry.location"
    static let currency = "obi.entry.currency"
}

func roundedYen(_ text: String) -> String {
    guard var amount = Money(text.trimmed)?.decimal else { return text }
    // Math.round 在半整数时向正方向取整。
    var floor = Decimal()
    NSDecimalRound(&floor, &amount, 0, .down)
    if amount - floor >= Decimal(string: "0.5")! { floor += 1 }
    return NSDecimalString(&floor, Locale(identifier: "en_US_POSIX"))
}
