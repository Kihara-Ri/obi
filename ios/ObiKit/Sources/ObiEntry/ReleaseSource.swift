// 移植 web/src/core/release-source.ts 的录入身份、数字参考及实物证据规则。
import Foundation
import ObiCore

/// 保留资料库候选的完整 JSON。
public struct ReleaseCandidate: Identifiable, Equatable, Sendable {
    /// 服务器原文。
    public let json: JSONValue
    /// 包装服务器候选。
    public init(_ json: JSONValue) { self.json = json }
    /// 发行版标识。
    public var id: String { json.text("id") }
    /// 专辑名。
    public var title: String { json.text("title") }
    /// 艺人。
    public var artist: String { json.text("artist") }
    /// 资料库页面。
    public var url: String { json.text("url") }
    /// 候选发行资料。
    public var releaseInfo: JSONValue { json["releaseInfo"] ?? .emptyObject }
    /// 服务端封面下载令牌。
    public var cover: String { json.text("cover") }
    /// 缩略图引用。
    public var coverSmall: String { json.text("coverSmall") }
    /// 合并进来的其他来源条目。
    public var alsoIn: [JSONValue] { json["alsoIn"]?.arrayValues ?? [] }
    /// 被折叠合并的条目数。
    public var folded: Int? { json["folded"]?.intValue }
}

/// 发行资料来源。
public enum ReleaseSource: String, CaseIterable, Sendable {
    /// MusicBrainz。
    case musicbrainz
    /// Discogs。
    case discogs
    /// Deezer。
    case deezer
    /// iTunes。
    case itunes
    /// 日本国会图书馆。
    case ndl

    /// 来源显示名。
    public var label: String {
        switch self {
        case .musicbrainz: "MusicBrainz"
        case .discogs: "Discogs"
        case .deezer: "Deezer"
        case .itunes: "iTunes"
        case .ndl: "国会图书馆"
        }
    }

    var prefix: String { self == .musicbrainz ? "" : rawValue + "-" }
    var identityKey: String {
        switch self {
        case .musicbrainz: "musicBrainzReleaseId"
        case .discogs: "discogsReleaseId"
        case .deezer: "deezerId"
        case .itunes: "itunesId"
        case .ndl: "ndlBibId"
        }
    }
}

/// 发行标识前缀对应的来源，裸标识来自 MusicBrainz。
public func sourceOf(_ id: String) -> ReleaseSource {
    ReleaseSource.allCases.first { !$0.prefix.isEmpty && id.hasPrefix($0.prefix) } ?? .musicbrainz
}

/// 已绑定的资料库来源。
public func boundSource(_ info: JSONValue?) -> ReleaseSource? {
    ReleaseSource.allCases.first { !(info?.text($0.identityKey) ?? "").isEmpty }
}

/// 已绑定的资料库显示名。
public func sourceName(_ info: JSONValue?) -> String { (boundSource(info) ?? .musicbrainz).label }

/// 候选的主来源与合并来源的显示名，按出现顺序去重。
public func candidateSources(_ candidate: ReleaseCandidate) -> [String] {
    let names = [sourceOf(candidate.id).label] + candidate.alsoIn.map {
        let source = $0.text("source")
        return ReleaseSource(rawValue: source)?.label ?? source
    }
    var seen: Set<String> = []
    return names.filter { !$0.isEmpty && seen.insert($0).inserted }
}

/// 取已绑定的发行标识。
public func identityOf(_ info: JSONValue?) -> String {
    guard let source = boundSource(info) else { return "" }
    return source.prefix + (info?.text(source.identityKey) ?? "")
}

/// 从标识生成身份字段，并清空旧身份的附属标记。
public func identityFromId(_ id: String) -> JSONValue {
    var fields = ["manualRelease", "regionCandidates", "alternateReleaseIds",
                  "barcodeConfirmedByUser", "pendingRelease", "catalogKind"]
    fields += ReleaseSource.allCases.map(\.identityKey)
    var identity = Dictionary(uniqueKeysWithValues: fields.map { ($0, "") })
    let source = sourceOf(id)
    identity[source.identityKey] = String(id.dropFirst(source.prefix.count))
    return textFields(identity)
}

/// 从候选生成身份字段，保留数字参考及 NDL 已人工核对的标记。
public func identityFromCandidate(_ candidate: ReleaseCandidate) -> JSONValue {
    let raw = candidate.releaseInfo
    var identity = identityFromId(candidate.id)
    if isDigitalReference(raw.overlay(identity).withText("catalogKind", raw.text("catalogKind"))) {
        identity = identity.withText("catalogKind", "digital")
    }
    if !identity.text("ndlBibId").isEmpty && raw.text("barcodeConfirmedByUser") == "1" {
        identity = identity.withText("barcodeConfirmedByUser", "1")
    }
    return identity
}

/// 判断资料是否只可作为数字参考。
public func isDigitalReference(_ info: JSONValue?) -> Bool {
    guard let info else { return false }
    if info.text("catalogKind") == "digital" || !info.text("itunesId").isEmpty || !info.text("deezerId").isEmpty {
        return true
    }
    let formats = mediaFormats(info).filter { !$0.isEmpty }
    return (formats.isEmpty ? info.text("format").components(separatedBy: " + ") : formats)
        .allSatisfy(digitalFormat)
}

/// 带入来源支持的实物事实，数字来源仅提供参考资料。
public func copyReleaseInfo(_ candidate: ReleaseCandidate, details: JSONValue? = nil) -> JSONValue {
    let raw = details ?? candidate.releaseInfo
    let identity = identityFromCandidate(candidate)
    var info = raw.overlay(identity).withText("country", regionCode(raw.text("country")))
    if identity.text("catalogKind").isEmpty {
        let fields = (info.objectMembers ?? []).filter { $0.key != "catalogKind" }
        info = .object(fields + (raw.retaining(["catalogKind"]).objectMembers ?? []))
    }
    guard isDigitalReference(info) else { return info }
    var scrubbed = ["country": "", "releaseDate": "", "label": "", "catalogNumber": "",
                    "packaging": "", "discCount": "", "edition": "", "catalogKind": "digital"]
    if digitalFormat(info.text("format")) { scrubbed["format"] = "" }
    info = info.overlay(textFields(scrubbed))
    if let media = info["media"]?.arrayValues {
        info = info.with("media", .array(media.map { $0.withText("format", "") }))
    }
    return info
}

/// 切换发行版时保留属于这张副本的人工观察。
public func copyEvidence(_ info: JSONValue?) -> JSONValue {
    info?.retaining(["matrix", "extras", "observations", "countryOverride"]) ?? .emptyObject
}
