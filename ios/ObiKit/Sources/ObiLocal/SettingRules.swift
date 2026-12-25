// 模块开关与展示组。对照 domain_settings.py 与 storage.py 的 set_modules、change_showcase_groups。
import Foundation
import ObiCore

enum SettingRules {
    static let moduleNames = ["acquisition", "trading", "circulation", "showcase"]
    static let showcaseKey = "showcase-groups-v1"

    static func modules(_ value: JSONValue?) throws -> LocalRow {
        let names = Set(moduleNames)
        guard let enabled = LocalRow(value), enabled.keys == names || enabled.keys == names.subtracting(["showcase"]) else {
            throw LocalRuleError.invalid("请提供完整的模块配置")
        }
        try ensure(enabled.members.allSatisfy { $0.value.boolValue != nil }, "模块开关必须为布尔值")
        try ensure(enabled["circulation"] != .bool(true) || enabled["acquisition"] == .bool(true), "海外周转需要同时启用购入记录")
        return LocalRow(moduleNames.map { JSONMember($0, enabled[$0] ?? .bool(false)) })
    }

    static func startPage(_ value: JSONValue) throws -> JSONValue {
        try ensure(["domestic", "gallery"].contains(value.stringValue ?? ""), "首页必须为收藏或展示")
        return value
    }

    static func group(id: String, name: JSONValue?, records: JSONValue?) throws -> LocalRow {
        guard let name = name?.stringValue?.stripped, 1...100 ~= name.pyLength else {
            throw LocalRuleError.invalid("展示组名称应为 1–100 字")
        }
        guard let items = records?.arrayValues, items.count <= 10000 else {
            throw LocalRuleError.invalid("展示组的副本清单不正确")
        }
        let ids = items.compactMap(\.stringValue)
        try ensure(ids.count == items.count && ids.allSatisfy(\.isRecordID), "展示组的副本编号不正确")
        try ensure(Set(ids).count == ids.count, "同一副本不能在展示组中重复")
        return ["id": .string(id), "name": .string(name), "recordIds": .strings(ids)]
    }
}

extension LocalStore {
    func setModules(_ body: LocalRow) throws -> JSONValue {
        let page = try body["startPage"].map(SettingRules.startPage)
        let enabled = try SettingRules.modules(body["enabled"])
        let before = try meta("modules-v1"), beforePage = try meta("start-page-v1")
        let saved = page ?? beforePage ?? .string("domestic")
        try setMeta("modules-v1", enabled.json)
        if let page { try setMeta("start-page-v1", page) }
        try audit("调整功能模块", ["before": before ?? .null, "after": enabled.json,
                              "beforeStartPage": beforePage ?? .null, "afterStartPage": saved])
        return LocalRow(dictionaryLiteral: ("ok", .bool(true)), ("enabled", enabled.json), ("startPage", saved)).json
    }

    func changeShowcase(_ body: LocalRow) throws -> JSONValue {
        let fields: [String: Set<String>] = ["create": ["name", "recordIds"], "update": ["id", "name", "recordIds"], "delete": ["id"]]
        let action = body.text("action")
        guard let wanted = fields[action], body.keys == wanted.union(["action", "expectedRevision"]) else {
            throw LocalRuleError.invalid("展示组操作或字段不正确")
        }
        guard let expected = body["expectedRevision"]?.intValue, expected >= 0 else {
            throw LocalRuleError.invalid("请提供有效的展示组版本")
        }
        let id = action == "create" ? newID() : body["id"]?.stringValue ?? ""
        try ensure(id.isRecordID, "展示组编号不正确")
        let incoming = action == "delete" ? nil : try SettingRules.group(id: id, name: body["name"], records: body["recordIds"])
        try requireModule("showcase")
        var doc = LocalRow(try meta(SettingRules.showcaseKey)) ?? ["revision": .int(0), "groups": .array([])]
        let revision = doc.revision
        guard revision == expected else { throw LocalRuleError.conflict("展示组已在其他设备修改，请刷新后重试") }
        var groups = doc[rows: "groups"]
        let position = groups.firstIndex { $0.id == id }
        try ensure(action == "create" || position != nil, "展示组不存在，请刷新后重试")
        let old = position.map { groups[$0] }
        if let incoming {
            let retained = Set(old?["recordIds"]?.arrayValues?.compactMap(\.stringValue) ?? [])
            for item in incoming["recordIds"]?.arrayValues?.compactMap(\.stringValue) ?? [] where !retained.contains(item) {
                try ensure(find(.records, item) != nil, "所选副本不存在，请刷新后重新选择")
            }
        }
        if let position {
            if let incoming { groups[position] = incoming } else { groups.remove(at: position) }
        } else if let incoming { groups.append(incoming) }
        try ensure(groups.count <= 1000, "展示组清单不正确")
        doc["revision"] = .int(revision + 1)
        doc[rows: "groups"] = groups
        try setMeta(SettingRules.showcaseKey, doc.json)
        let name = ["create": "创建展示组", "update": "修改展示组", "delete": "删除展示组"][action]!
        try audit(name, ["groupId": .string(id), "before": old?.json ?? .null, "after": incoming?.json ?? .null,
                         "beforeRevision": .int(revision), "afterRevision": .int(revision + 1)])
        var reply: LocalRow = ["ok": .bool(true)]
        reply.merge(doc)
        return reply.json
    }
}
