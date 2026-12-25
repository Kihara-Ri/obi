// 实物包装与黑胶规格校验。对照 vendor/album_data/packaging.py 与 domain_record.clean_vinyl。
import Foundation
import ObiCore
import ObiEntry

enum PackagingRules {
    private static let roles: Set = ["front", "back", "spine", "insideSpine", "insideLeft", "insideRight",
                                     "insideCenter", "insideExtra", "disc", "disc2", "disc3", "disc4", "outer"]
    private static let choices: [(String, [String])] = [
        ("structure", ["jewel", "card-sleeve", "gatefold", "digipak", "digibook", "rigid-box", "unknown"]),
        ("thickness", ["slim", "standard", "thick"]), ("pockets", ["left", "right", "both"]),
        ("pocketOpening", ["outer", "inner"]), ("holder", ["tray", "pocket"]),
        ("tray", ["clear", "black", "white"]), ("finish", ["uncoated", "matte", "gloss"]),
    ]

    static func clean(_ raw: JSONValue) throws -> LocalRow {
        if raw == .null { return LocalRow() }
        guard let value = LocalRow(raw) else { throw LocalRuleError.invalid("包装资料格式不正确") }
        let extra: Set = ["panels", "discs", "miniLP", "slipcase", "size", "photos", "photoRegions"]
        try ensure(value.keys.subtracting(extra).subtracting(choices.map(\.0)).isEmpty, "包装资料包含未知字段")
        var result = LocalRow()
        for (key, options) in choices {
            guard let item = value[key] else { continue }
            try ensure(options.contains(item.stringValue ?? ""), "包装选项无效：\(key)")
            result[key] = item
        }
        for (key, range) in [("panels", 2...4), ("discs", 1...4)] {
            guard let item = value[key] else { continue }
            try ensure(item.intValue.map(range.contains) == true, "包装数量无效：\(key)")
            result[key] = item
        }
        for key in ["miniLP", "slipcase"] {
            guard let item = value[key] else { continue }
            try ensure(item.boolValue != nil, "包装标记无效：\(key)")
            result[key] = item
        }
        if let raw = value["size"] {
            guard let size = LocalRow(raw), size.keys == ["width", "height", "depth"] else {
                throw LocalRuleError.invalid("请提供完整的包装宽、高、厚度")
            }
            for (key, range) in [("width", 50.0...500), ("height", 50...700), ("depth", 0.1...300)] {
                try ensure(number(size[key]).map(range.contains) == true, "包装尺寸无效：\(key)")
            }
            result["size"] = raw
        }
        if let raw = value["photos"] {
            guard let photos = LocalRow(raw), photos.keys.isSubset(of: roles) else {
                throw LocalRuleError.invalid("包装贴图位置无效")
            }
            try ensure(photos.members.allSatisfy { $0.value.intValue.map((0..<30).contains) == true }, "包装贴图照片序号无效")
            result["photos"] = raw
        }
        if let raw = value["photoRegions"] {
            guard let regions = LocalRow(raw), regions.keys.isSubset(of: roles) else {
                throw LocalRuleError.invalid("包装贴图区域位置无效")
            }
            for region in regions.members { try checkRegion(region) }
            result["photoRegions"] = raw
        }
        return result
    }

    private static func checkRegion(_ region: JSONMember) throws {
        let values = region.value.arrayValues?.compactMap { number($0) } ?? []
        try ensure(values.count == 8 && region.value.arrayValues?.count == 8 && values.allSatisfy { 0...1 ~= $0 },
                   "包装贴图区域坐标无效：\(region.key)")
        let turns = (0..<4).map { index -> Double in
            func point(_ offset: Int) -> (x: Double, y: Double) {
                let at = (index + offset) % 4 * 2
                return (values[at], values[at + 1])
            }
            let (a, b, c) = (point(0), point(1), point(2))
            return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
        }
        try ensure(turns.allSatisfy { $0 > 1e-8 } || turns.allSatisfy { $0 < -1e-8 },
                   "包装贴图区域须为有序凸四边形：\(region.key)")
    }

    private static func number(_ value: JSONValue?) -> Double? {
        guard case .number(let raw) = value, let number = Double(raw), number.isFinite else { return nil }
        return number
    }

    static func cleanVinyl(_ raw: JSONValue) throws -> LocalRow? {
        if raw == .null { return nil }
        let grades = ["M", "NM", "VG+", "VG", "G"]
        let options = [("size", ["7", "10", "12"]), ("speed", ["33", "45", "78"]), ("mediaGrade", grades), ("sleeveGrade", grades)]
        guard let value = LocalRow(raw), value.keys.subtracting(options.map(\.0) + ["color"]).isEmpty else {
            throw LocalRuleError.invalid("黑胶规格格式不正确")
        }
        var result = LocalRow()
        for (key, allowed) in options where !value[key].blank {
            try ensure(allowed.contains(value[key]?.stringValue ?? ""), "黑胶规格取值不正确")
            result[key] = value[key]
        }
        if !value["color"].blank {
            guard let color = value["color"]?.stringValue?.stripped, color.pyLength <= 40 else {
                throw LocalRuleError.invalid("彩胶颜色应为 40 字以内的文字")
            }
            if !color.isEmpty { result["color"] = .string(color) }
        }
        return result.members.isEmpty ? nil : result
    }
}
