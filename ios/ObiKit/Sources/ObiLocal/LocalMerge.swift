// 把离线期间的操作按原顺序交给服务器（D-074）。编号两边推导一致，这里只处理版本号和已被改过的资料。
import Foundation
import ObiCore

/// 离线期间的一次操作，标识、路径与发生时刻原样交给服务器。
public struct LocalOperation: Sendable, Equatable {
    /// 操作标识，与服务器的 `Idempotency-Key` 相同。
    public let key: String
    /// 写接口路径。
    public let path: String
    /// 要发送的正文。
    public let body: Data
    /// 发生时刻，Unix 秒。
    public let at: Int
    /// 给人看的一句话。
    public let summary: String
}

/// 一次离线操作该如何处理。
public enum LocalMergeStep: Sendable, Equatable {
    /// 照常发送。
    case send(LocalOperation)
    /// 服务器上的同一条资料也改过，交给用户决定。
    case conflict(LocalOperation, message: String)
    /// 服务器已有自己的设置，不用这台手机的覆盖。
    case skip(LocalOperation)
}

extension LocalLedger {
    /// 正文带整份设置版本号的接口，发送前要换成服务器当前的版本号。
    public static let revisionPaths: Set<String> = ["/api/reservations", "/api/showcase/groups"]

    /// 这类接口修改的设置项。
    public static func settingKey(_ path: String) -> String? {
        ["/api/reservations": ReservationRules.key, "/api/showcase/groups": SettingRules.showcaseKey][path]
    }

    /// 还没交给服务器的操作数。
    public func remaining() throws -> Int {
        try store.pendingCount()
    }

    /// 这份账本从哪个服务器留下来，新建的本机账本为 nil。
    public func source() throws -> String? { try store.local("base")?["origin"]?.stringValue }

    /// 合并开始时核对服务器从那以后改过哪些资料，只在第一次调用时计算。
    public func beginMerge(server: SyncChanges) throws {
        guard try store.local("changed") == nil else { return }
        let base = try store.local("base")
        let changed = base.map { LocalBase.changed(from: $0, to: LocalBase.fingerprint(server)) } ?? []
        try store.setLocal("changed", .strings(changed.sorted()))
    }

    /// 下一项要处理的操作。版本号改写后先落盘，断线重发时字节不变。
    public func nextMerge(settings: JSONValue, modules: JSONValue) throws -> LocalMergeStep? {
        guard let row = try store.nextPending() else { return nil }
        let (key, path, original, at, sent) = row
        let summary = LocalSummary.text(path: path, body: original)
        func operation(_ body: Data) -> LocalOperation { .init(key: key, path: path, body: body, at: at, summary: summary) }
        if let sent { return .send(operation(sent)) }

        let body = try LocalRebase.rewrite(original, path: path, settings: settings, aliases: aliases())
        if path == "/api/modules" {
            let current = LocalBase.modules(modules)
            guard try modules["configured"] != .bool(true) || current == store.local("modules") else { return .skip(operation(body)) }
        }
        let changed = Set(try store.local("changed")?.arrayValues?.compactMap(\.stringValue) ?? [])
        if !changed.isDisjoint(with: LocalBase.touched(path: path, body: try JSONValue(data: body))) {
            return .conflict(operation(body), message: "服务器上的同一条资料也改过，请核对后重试")
        }
        try store.saveSentBody(body, for: key)
        return .send(operation(body))
    }

    /// 服务器已处理这项操作。`reply` 为 nil 表示被拒绝或跳过。
    public func finishMerge(_ operation: LocalOperation, reply: Data?) throws {
        let json = reply.flatMap { try? JSONValue(data: $0) }
        try store.transaction {
            try store.markMerged(operation.key)
            guard let json else { return }
            if operation.path == "/api/modules" { try store.setLocal("modules", LocalBase.modules(json)) }
            // 服务器已有同名客户时，委托记到那位名下，之后的操作要换成那位的编号。
            let person = LocalStore.derivedID(operation.key, 0), order = LocalStore.derivedID(operation.key, 1)
            if operation.path == "/api/reservations", let owner = json["people"]?.arrayValues?.first(where: { owner in
                owner["orders"]?.arrayValues?.contains { $0["id"]?.stringValue == order } == true
            }), let id = owner["id"]?.stringValue, id != person {
                var known = LocalRow(try store.local("aliases")) ?? [:]
                known[person] = .string(id)
                try store.setLocal("aliases", known.json)
            }
        }
    }

    /// 合并没做完就断开：把被服务器拒绝、还在待处理里的几项放回来，下次再合并。
    public func reopen(_ keys: [String]) throws -> [String] {
        try store.reopenMerged(keys)
    }

    /// 本机编号到服务器编号的对照，仅在客户同名时出现。
    public func aliases() throws -> [String: String] {
        Dictionary(LocalRow(try store.local("aliases"))?.members.compactMap { item in item.value.stringValue.map { (item.key, $0) } } ?? []) { $1 }
    }
}

/// 改写离线操作的正文：换上服务器当前的版本号和对应的客户编号。
public enum LocalRebase {
    /// 没有需要改的内容时返回原字节。
    public static func rewrite(_ body: Data, path: String, settings: JSONValue, aliases: [String: String]) throws -> Data {
        guard var row = LocalRow(try JSONValue(data: body)) else { return body }
        let before = row
        if !aliases.isEmpty { row = LocalRow(replace(row.json, aliases)) ?? row }
        if let key = LocalLedger.settingKey(path) { row["expectedRevision"] = .int(settings[key]?["revision"]?.intValue ?? 0) }
        return row == before ? body : try row.json.encoded()
    }

    private static func replace(_ value: JSONValue, _ aliases: [String: String]) -> JSONValue {
        switch value {
        case .string(let text): .string(aliases[text] ?? text)
        case .array(let items): .array(items.map { replace($0, aliases) })
        case .object(let members): .object(members.map { JSONMember($0.key, replace($0.value, aliases)) })
        default: value
        }
    }
}
