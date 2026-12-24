// 副本的实物照片与资料更正。对照 storage.py 的 prepare_photos、correct_record_metadata。
import Foundation
import ObiCore

extension LocalStore {
    // MARK: 照片

    func photoNames(_ id: String) throws -> [String] {
        try local("photos:" + id)?.arrayValues?.compactMap(\.stringValue) ?? []
    }

    /// 条目是保留的旧序号或新照片。文件按内容命名，顺序随账本事务提交。
    func applyPhotos(_ value: JSONValue?, to row: inout LocalRow, old: LocalRow?, explicitPackaging: Bool) throws {
        let count = old?["photoCount"]?.intValue ?? 0
        if let value, value != .null {
            guard let entries = value.arrayValues else { throw LocalRuleError.invalid("照片数据不正确") }
            let names = try photoNames(row.id)
            let indexes = entries.compactMap(\.intValue)
            let trimming = entries.count <= names.count && indexes.count == entries.count && Set(indexes).count == indexes.count
            try ensure(entries.count <= LocalFiles.maxPhotos || trimming, "每个副本最多可上传 \(LocalFiles.maxPhotos) 张实物照片")
            let next = try entries.map { entry -> String in
                if let index = entry.intValue {
                    try ensure(names.indices.contains(index), "照片序号不存在，请刷新页面后重试")
                    return names[index]
                }
                guard let image = entry.stringValue.flatMap(LocalFiles.decode) else {
                    throw LocalRuleError.invalid("照片数据损坏，请重新选择图片")
                }
                try ensure(image.data.count <= 8 * 1024 * 1024, "单张照片过大，请重拍或压缩后再上传")
                return try files.save(photo: image.data, ext: image.ext)
            }
            try setLocal("photos:" + row.id, .strings(next))
            row["photoCount"] = .int(next.count)
            if old == nil || indexes != Array(0..<count) || indexes.count != entries.count {
                row["photoRevision"] = .int((old?["photoRevision"]?.intValue ?? 0) + 1)
            } else { row["photoRevision"] = old?["photoRevision"] }
            if !explicitPackaging { remapPackaging(&row, entries: entries) }
        } else {
            row["photoCount"] = .int(count)
            if old != nil { row["photoRevision"] = old?["photoRevision"] }
        }
        let used = row["packaging"]?["photos"]?.objectMembers?.compactMap(\.value.intValue) ?? []
        let total = row["photoCount"]?.intValue ?? 0
        try ensure(used.allSatisfy { $0 < total }, "包装贴图引用的实物照片不存在")
    }

    /// 只改照片时，包装贴图跟着原照片走，照片删掉的面随之去掉。
    private func remapPackaging(_ row: inout LocalRow, entries: [JSONValue]) {
        guard var packaging = LocalRow(row["packaging"]), let roles = packaging["photos"]?.objectMembers, !roles.isEmpty else { return }
        let mapped = roles.compactMap { role in
            entries.firstIndex { $0.intValue != nil && $0.intValue == role.value.intValue }.map { JSONMember(role.key, .int($0)) }
        }
        packaging["photos"] = .object(mapped)
        if let regions = packaging["photoRegions"]?.objectMembers {
            let before = Set(roles.map(\.key)), after = Set(mapped.map(\.key))
            packaging["photoRegions"] = .object(regions.filter {
                after.contains($0.key) || $0.key == "front" && !before.contains("front")
            })
        }
        row["packaging"] = packaging.json
    }

    // MARK: 更正

    func correctRecord(_ body: LocalRow) throws -> JSONValue {
        let limits = [("title", "专辑名", 500), ("catalogNumber", "唱片编号", 5000)]
        let given = body.keys.subtracting(["id", "revision"])
        try ensure(!given.isEmpty && given.isSubset(of: limits.map(\.0)), "更正只接受副本编号、版本号、专辑名和唱片编号，至少填写一项更正")
        guard let id = body["id"]?.stringValue, let revision = body["revision"]?.intValue, revision >= 1 else {
            throw LocalRuleError.invalid("更正需要有效的副本编号和版本号")
        }
        var values = LocalRow()
        for (key, label, limit) in limits where body.has(key) {
            guard let text = body[key]?.stringValue, text.pyLength <= limit else {
                throw LocalRuleError.invalid("\(label)须为不超过 \(limit) 字的文字")
            }
            values[key] = .string(text.stripped)
        }
        try ensure(values["title"] != .string(""), "请填写专辑名")
        var row = try get(.records, .string(id))
        guard row.revision == revision else { throw LocalRuleError.conflict("副本已变更，请重新读取后再更正") }
        var before = LocalRow()
        if let title = values["title"], title != row["title"] {
            before["title"] = row["title"]
            row["title"] = title
        }
        if let number = values["catalogNumber"] {
            var info = LocalRow(row["releaseInfo"]) ?? [:]
            if number.stringValue != info.text("catalogNumber") {
                before["catalogNumber"] = info["catalogNumber"] ?? .null
                info["catalogNumber"] = number
                row["releaseInfo"] = info.json
            }
        }
        var reply: LocalRow = ["id": .string(id), "revision": .int(revision), "changed": .bool(false), "audit": .array([])]
        guard !before.members.isEmpty else { return reply.json }
        row.bump()
        try put(.records, row)
        let after = LocalRow(before.members.map { JSONMember($0.key, values[$0.key]!) })
        try audit("更正副本资料", ["id": .string(id), "before": before.json, "after": after.json])
        reply.merge(["revision": .int(row.revision), "changed": .bool(true), "audit": .array(try recentAudit(1))])
        reply.merge(after)
        return reply.json
    }
}
