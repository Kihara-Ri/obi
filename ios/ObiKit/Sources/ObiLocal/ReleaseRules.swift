// 发行资料校验。对照 domain_release.py 与 server/inventory/record_release.py。
// 没有服务器时不能核对资料库版本，只接受手动录入，已绑定的旧版本原样保留。
import Foundation
import ObiCore
import ObiEntry

enum ReleaseRules {
    static let fields = ["catalogNumber", "barcode", "label", "country", "releaseDate", "packaging",
                         "edition", "format", "discCount", "matrix", "extras", "observations", "musicBrainzReleaseId",
                         "discogsReleaseId", "deezerId", "itunesId", "ndlBibId", "manualRelease", "unofficial",
                         "regionCandidates", "alternateReleaseIds", "barcodeConfirmedByUser", "countryOverride",
                         "pendingRelease", "catalogKind"]
    private static let identities = [("musicBrainzReleaseId", ""), ("discogsReleaseId", "discogs-"),
                                     ("deezerId", "deezer-"), ("itunesId", "itunes-"), ("ndlBibId", "ndl-")]
    private static let formats = [
        ("musicBrainzReleaseId", "[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}", "MusicBrainz 发行版本编号不正确"),
        ("discogsReleaseId", "[1-9][0-9]{0,9}", "Discogs 发行版本编号不正确"),
        ("deezerId", "[1-9][0-9]{0,9}", "Deezer 发行版本编号不正确"),
        ("itunesId", "[1-9][0-9]{0,11}", "iTunes 发行版本编号不正确"),
        ("ndlBibId", "[0-9]{9,12}", "国会图书馆书目编号不正确"),
    ]

    static func identity(_ info: LocalRow) -> String {
        identities.first { info[$0.0].truthy }.map { $0.1 + info.text($0.0) } ?? ""
    }

    static func barcode(_ value: String) throws -> String {
        if value.isEmpty { return "" }
        let digits = value.precomposedStringWithCompatibilityMapping
            .replacingOccurrences(of: #"[\s-]"#, with: "", options: .regularExpression)
        try ensure(digits.matches("(?:[0-9]{8}|[0-9]{12,14})"), "请填写完整的 8、12、13 或 14 位条形码数字")
        try ensure(barcodeError(digits).isEmpty, "条形码校验位不正确，请检查数字或重拍清晰的背面照片")
        return digits
    }

    static func clean(_ value: JSONValue?) throws -> LocalRow {
        guard let value = LocalRow(value) else { throw LocalRuleError.invalid("发行资料格式不正确") }
        var result = LocalRow()
        for key in fields {
            let raw = value[key] ?? .string("")
            let text = raw == .null ? "" : raw.stringValue
            guard let text, text.pyLength <= 5000 else {
                throw LocalRuleError.invalid("发行资料应为文字，且每项不超过 5000 字")
            }
            result[key] = .string(text.stripped)
        }
        for (key, pattern, message) in formats where result[key].truthy {
            try ensure(result.text(key).matches(pattern), message)
        }
        let flag: (String) -> Bool = { ["", "1"].contains(result.text($0)) }
        try ensure(flag("manualRelease"), "手动录入标记不正确")
        try ensure(flag("unofficial"), "非官方发行标记不正确")
        try ensure(flag("pendingRelease") && ["", "digital"].contains(result.text("catalogKind")), "发行版核对状态不正确")
        let override = result.text("countryOverride")
        try ensure(override.isEmpty || !regionCode(override).isEmpty, "请选择有效的发行地区")
        result["countryOverride"] = .string(regionCode(override))
        if result["barcodeConfirmedByUser"].truthy {
            let clash = ["musicBrainzReleaseId", "discogsReleaseId", "deezerId", "itunesId", "manualRelease", "unofficial"]
            try ensure(result.text("barcodeConfirmedByUser") == "1" && result["ndlBibId"].truthy
                       && !clash.contains { result[$0].truthy }, "用户确认条码须绑定国会图书馆发行版")
            result["barcode"] = .string(try barcode(result.text("barcode")))
            try ensure(result["barcode"].truthy, "请输入完整的条形码")
        }
        if result["unofficial"].truthy {
            try ensure(identity(result).isEmpty, "非官方发行不能绑定资料库版本")
            result["manualRelease"] = .string("1")
        }
        try cleanRegions(&result)
        let tracks = value["tracklist"] ?? .array([])
        guard let items = tracks.arrayValues, items.count <= 500,
              items.allSatisfy({ ($0.stringValue?.pyLength ?? 501) <= 500 }) else {
            throw LocalRuleError.invalid("曲目资料格式不正确")
        }
        result["tracklist"] = .strings(items.compactMap { $0.stringValue?.stripped }.filter { !$0.isEmpty })
        if let media = value["media"] { result["media"] = try cleanMedia(media) }
        return result
    }

    private static func cleanRegions(_ result: inout LocalRow) throws {
        func parts(_ key: String) -> [String] {
            result.text(key).components(separatedBy: "/").map(\.stripped).filter { !$0.isEmpty }
        }
        let regions = parts("regionCandidates"), alternates = parts("alternateReleaseIds")
        guard !regions.isEmpty || !alternates.isEmpty else { return }
        try ensure(!identity(result).isEmpty, "同版多地区须绑定一个资料库版本")
        try ensure(regions.count <= 30 && regions.allSatisfy { $0.matches("[A-Za-z]{2}") }, "候选地区格式不正确")
        try ensure(alternates.count <= 30 && alternates.allSatisfy {
            $0.matches("(?:(?:discogs|deezer|itunes|ndl)-)?[0-9a-f-]{1,40}")
        }, "同版其他条目格式不正确")
        result["regionCandidates"] = .string(regions.map { $0.uppercased() }.joined(separator: " / "))
        result["alternateReleaseIds"] = .string(alternates.joined(separator: " / "))
        result["country"] = .string("")
    }

    private static func cleanMedia(_ value: JSONValue) throws -> JSONValue {
        guard let discs = value.arrayValues, discs.count <= 40 else {
            throw LocalRuleError.invalid("发行介质资料格式不正确")
        }
        var total = 0
        return .array(try discs.enumerated().map { index, raw in
            guard let disc = LocalRow(raw) else { throw LocalRuleError.invalid("发行介质资料格式不正确") }
            guard let position = (disc["position"] ?? .int(index + 1)).intValue, 1...99 ~= position else {
                throw LocalRuleError.invalid("发行介质编号不正确")
            }
            guard let format = (disc["format"] ?? .string("")).stringValue, format.pyLength <= 80,
                  let title = (disc["title"] ?? .string("")).stringValue, title.pyLength <= 200 else {
                throw LocalRuleError.invalid("发行介质名称格式不正确")
            }
            guard let tracks = (disc["tracks"] ?? .array([])).arrayValues, total + tracks.count <= 500 else {
                throw LocalRuleError.invalid("曲目数量超出限制")
            }
            total += tracks.count
            let cleaned = try tracks.enumerated().compactMap { try cleanTrack($1, fallback: $0 + 1) }
            return LocalRow(dictionaryLiteral: ("position", .int(position)), ("format", .string(format.stripped)),
                            ("title", .string(title.stripped)), ("tracks", .array(cleaned))).json
        })
    }

    private static func cleanTrack(_ raw: JSONValue, fallback: Int) throws -> JSONValue? {
        guard let track = LocalRow(raw), let number = (track["position"] ?? .int(fallback)).intValue, 1...999 ~= number,
              let name = (track["title"] ?? .string("")).stringValue, name.pyLength <= 500 else {
            throw LocalRuleError.invalid("曲目资料格式不正确")
        }
        if name.stripped.isEmpty { return nil }
        var row: LocalRow = ["position": .int(number), "title": .string(name.stripped)]
        if let label = track["number"], label != .null {
            guard let text = label.stringValue?.stripped, text.pyLength <= 8 else {
                throw LocalRuleError.invalid("曲目资料格式不正确")
            }
            if !text.isEmpty { row["number"] = .string(text) }
        }
        if let length = track["lengthMs"], length != .null {
            guard let value = length.intValue, 0...86_400_000 ~= value else {
                throw LocalRuleError.invalid("曲目时长格式不正确")
            }
            row["lengthMs"] = .int(value)
        }
        return row.json
    }

    /// 保存前核对版本是否变化。换绑资料库版本要联网核对，留给服务器。
    static func prepare(_ incoming: JSONValue, previous: LocalRow) throws -> LocalRow {
        guard let raw = LocalRow(incoming) else { throw LocalRuleError.invalid("发行资料格式不正确") }
        var info = try clean(incoming)
        let edition = identity(info), oldEdition = identity(previous), oldCode = previous.text("barcode")
        if info.text("barcode") != oldCode || edition != oldEdition {
            info["barcode"] = .string(try barcode(info.text("barcode")))
        }
        let changed = info.text("barcode") != oldCode || edition != oldEdition
        let oldCountry = previous.text("country")
        if info.text("regionCandidates") != previous.text("regionCandidates") {
            let codes = info.text("regionCandidates").components(separatedBy: " / ").filter { !$0.isEmpty }.map { regionCode($0) }
            try ensure(!codes.contains(""), "请选择有效的发行地区")
            var seen = Set<String>()
            info["regionCandidates"] = .string(codes.filter { seen.insert($0).inserted }.joined(separator: " / "))
        }
        let shared = info["regionCandidates"].truthy || info["alternateReleaseIds"].truthy
        if !shared, info.text("country") != oldCountry {
            let code = regionCode(info.text("country"))
            try ensure(!info["country"].truthy || !code.isEmpty, "请选择有效的发行地区")
            info["country"] = .string(code)
        }
        if !raw.has("countryOverride"), previous["countryOverride"].truthy {
            info["countryOverride"] = previous["countryOverride"]
        }
        let confirmed = previous.text("barcodeConfirmedByUser") == "1"
        if !changed, confirmed {
            try ensure((raw["barcodeConfirmedByUser"] ?? .string("1")).stringValue == "1", "如需取消用户确认，请重新选择发行版")
            info["barcodeConfirmedByUser"] = .string("1")
        }
        if changed {
            try ensure(edition.isEmpty, "核对资料库版本需要连接服务器，可先保存为待核对")
            try ensure(info.text("manualRelease") == "1" || info.text("pendingRelease") == "1",
                       "条码或发行版本已修改，请重新查询并选择，或保存为待核对")
        }
        let digital = !edition.isEmpty && (isDigital(info) || isDigital(previous))
        if digital {
            info["catalogKind"] = .string("digital")
            if info["format"].truthy, isDigital(["format": info["format"]!]) { info["format"] = .string("") }
        } else if !edition.isEmpty {
            try ensure(!info["pendingRelease"].truthy, "保存待核对记录前请先取消实体发行版绑定")
        }
        if !shared, info.text("country") != oldCountry {
            if !info["countryOverride"].truthy {
                info["countryOverride"] = .string(info["country"].truthy ? info.text("country") : "XU")
            }
            info["country"] = .string(edition.isEmpty ? "" : oldCountry)
        }
        return info
    }

    private static func isDigital(_ info: LocalRow) -> Bool {
        if info["itunesId"].truthy || info["deezerId"].truthy || info.text("catalogKind") == "digital" { return true }
        let discs = info[rows: "media"].map { $0.text("format") }.filter { !$0.isEmpty }
        let formats = discs.isEmpty ? info.text("format").components(separatedBy: " + ") : discs
        return formats.allSatisfy { $0.contains(pattern: #"\b(?:digital|file|mp3|flac|wav|download)\b"#) }
    }
}
