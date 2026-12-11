// 读取会随账本整份更新的操作日志与模块设置。

/// 服务端最近操作的一条审计记录。
public struct AuditEntry: Equatable, Sendable {
    /// 服务器原始 JSON。
    public let json: JSONValue

    /// 创建只读视图。缺失或类型错误的字段读取为 nil。
    public init(_ json: JSONValue) { self.json = json }

    /// 审计流水号。
    public var id: Int? { json["id"]?.intValue }
    /// 操作时间。
    public var at: String? { json["at"]?.stringValue }
    /// 操作类型。
    public var action: String? { json["action"]?.stringValue }
    /// 服务器提供的操作数据 JSON 文本。
    public var data: String? { json["data"]?.stringValue }
}

/// 实例的模块设置。
public struct Modules: Equatable, Sendable {
    /// 服务器原始 JSON。
    public let json: JSONValue

    /// 创建只读视图。缺失或类型错误的字段读取为 nil。
    public init(_ json: JSONValue) { self.json = json }

    /// 是否已明确配置。
    public var configured: Bool? { json["configured"]?.boolValue }
    /// 是否需要初始化设置。
    public var needsSetup: Bool? { json["needsSetup"]?.boolValue }
    /// 启动页原值。
    public var startPage: String? { json["startPage"]?.stringValue }
    /// 是否启用买入管理。
    public var acquisition: Bool? { json["enabled"]?["acquisition"]?.boolValue }
    /// 是否启用二手交易。
    public var trading: Bool? { json["enabled"]?["trading"]?.boolValue }
    /// 是否启用跨境流通。
    public var circulation: Bool? { json["enabled"]?["circulation"]?.boolValue }
    /// 是否启用收藏展示。
    public var showcase: Bool? { json["enabled"]?["showcase"]?.boolValue }
}
