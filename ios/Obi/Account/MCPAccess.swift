// 从服务端读取权限等级、分组与闲置判断。列表模型不接收一次性令牌。
import Foundation

struct MCPAccess: Decodable, Equatable {
    var available: Bool
    var reason: String?
    var path: String?
    struct Bundle: Decodable, Equatable, Identifiable {
        let id, label, summary: String
        let scopes: [String]
    }
    struct Permission: Decodable, Equatable, Identifiable {
        let id, label, effect: String
        let write: Bool
    }
    var permissions: [Permission]?
    var bundles: [Bundle]?
    var allowed: [String] { (permissions ?? []).map(\.id) }
    var presets: [Bundle] { bundles ?? [] }
    var clients: [Connection]?
    struct Grant: Decodable, Equatable {
        let id: String
        let name: String?
        let scopes: [String]
        let createdAt: Double
        let lastUsed: Double?
        let redirectUri: String
        let expiresAt: Double?
        var idle, group, mark, source, resource: String?
    }
    var grants: [Grant]?
    struct Connection: Decodable, Equatable, Identifiable {
        let name: String
        let scopes: [String]
        let createdAt: String?
        let lastUsed: Double?
        var mcpOnly: Bool?
        var grant: Grant?
        var idle: String?
        var id: String { grant.map { "grant:" + $0.id } ?? "client:" + name }
        /// superseded：同一客户端已有更新的授权且这条没再用过；unused：很久没用。空串为在用。
        var idleReason: String { (grant?.idle ?? idle) ?? "" }
        var group: String { grant?.group ?? id }
        var mark: String { grant?.mark.flatMap { $0.isEmpty ? nil : $0 } ?? String(name.prefix(1)).uppercased() }
        var editable: Bool { grant?.scopes.contains("mcp:connect") ?? true }
        var created: Double {
            if let grant { return grant.createdAt }
            guard let createdAt else { return 0 }
            return ISO8601DateFormatter().date(from: createdAt)?.timeIntervalSince1970 ?? 0
        }
    }
    func level(_ scopes: [String]) -> String {
        if scopes.contains("app:ledger") { return "完整使用账本" }
        if let exact = presets.first(where: { Set($0.scopes) == Set(scopes) }) { return exact.label }
        if let gap = gap(scopes) { return "\(gap.level.label) · 少 \(gap.missing.count) 项" }
        return scopes.isEmpty ? "仅连接" : "自定义权限"
    }
    /// 只比某一等级少几项。多出任何一项都不算，标签不会说小实际权限。规则同网页 scopes.ts 的 levelGap。
    func gap(_ scopes: [String]) -> (level: Bundle, missing: [String])? {
        let held = Set(scopes)
        guard !presets.contains(where: { Set($0.scopes) == held }) else { return nil }
        for level in presets where held.isSubset(of: level.scopes) {
            let missing = level.scopes.filter { !held.contains($0) }
            if missing.count <= 3, held.count > missing.count { return (level, missing) }
        }
        return nil
    }
    func label(_ scope: String) -> String {
        permissions?.first { $0.id == scope }?.label ?? (scope == "app:ledger" ? "完整使用账本" : scope)
    }
    func writes(_ scope: String) -> Bool {
        scope == "app:ledger" || permissions?.first { $0.id == scope }?.write == true
    }
    struct Group: Equatable, Identifiable {
        let id: String
        var members: [Connection]
    }
    /// 在用的连接按客户端归组，组的先后沿用列表顺序。
    static func grouped(_ list: [Connection]) -> [Group] {
        var result: [Group] = []
        for item in list {
            if let at = result.firstIndex(where: { $0.id == item.group }) { result[at].members.append(item) }
            else { result.append(Group(id: item.group, members: [item])) }
        }
        return result
    }
    func connections() -> [Connection] {
        let web = (grants ?? []).map { grant in
            Connection(name: grant.name ?? "未署名的客户端", scopes: grant.scopes.filter { $0 != "mcp:connect" },
                       createdAt: nil, lastUsed: grant.lastUsed, grant: grant)
        }
        return ((clients ?? []) + web).sorted { ($0.lastUsed ?? $0.created) > ($1.lastUsed ?? $1.created) }
    }
    static func ago(_ seconds: Double, now: Double = Date().timeIntervalSince1970) -> String {
        let delta = max(0, now - seconds)
        if delta < 60 { return "刚刚" }
        if delta < 3600 { return "\(Int(delta / 60)) 分钟前" }
        if delta < 86400 { return "\(Int(delta / 3600)) 小时前" }
        if delta < 604800 { return "\(Int(delta / 86400)) 天前" }
        return Date(timeIntervalSince1970: seconds).formatted(date: .numeric, time: .omitted)
    }
}
