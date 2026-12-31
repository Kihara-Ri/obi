// 移植 web/src/core/record-requirements.ts，对照 server/record_requirements.py。
import Foundation
import ObiCore

/// 新增表单的必填项或尚未完成的工作。
public enum EntryNeed: String, Identifiable, CaseIterable, Sendable {
    /// 发行版。
    case release
    /// 介质。
    case medium
    /// 专辑名。
    case title
    /// 艺人。
    case artist
    /// 地区。
    case region
    /// 包装。
    case packaging
    /// 侧标。
    case obi
    /// 买入金额。
    case price
    /// 买入日期。
    case date
    /// 购买渠道。
    case location
    /// 入库位置。
    case status
    /// 发行资料请求尚未完成。
    case reading
    /// 封面匹配尚未完成。
    case cover
    /// 照片压缩尚未完成。
    case photos

    /// 稳定字段键。
    public var key: String { rawValue }
    /// 用于列表绑定的标识。
    public var id: String { key }
    /// 网页同口径中文名。
    public var label: String {
        switch self {
        case .release: "发行版"
        case .medium: "介质"
        case .title: "专辑名"
        case .artist: "艺人"
        case .region: "地区"
        case .packaging: "包装"
        case .obi: "侧标"
        case .price: "买入金额"
        case .date: "买入日期"
        case .location: "购买渠道"
        case .status: "入库位置"
        case .reading: "读取发行资料中"
        case .cover: "封面匹配中"
        case .photos: "照片处理中"
        }
    }
}

/// 必填规则使用同一套稳定字段。
public typealias Need = EntryNeed

/// 绑定了发行版，或已经选定手动录入类型。
public func releaseSettled(_ info: JSONValue) -> Bool {
    !identityOf(info).isEmpty || ["manualRelease", "pendingRelease", "unofficial"].contains { info.text($0) == "1" }
}

/// 副本的实物地区，人工确认优先。
public func copyRegion(_ info: JSONValue) -> String {
    let override = info.text("countryOverride").uppercased()
    if !override.isEmpty { return override == "XU" ? "" : override }
    if info.text("pendingRelease") == "1" || isDigitalReference(info) { return "" }
    let country = info.text("country").uppercased()
    if !country.isEmpty { return country == "XU" ? "" : country }
    return info.text("regionCandidates").components(separatedBy: "/").map { $0.trimmed.uppercased() }
        .filter { !$0.isEmpty && $0 != "XU" }.joined(separator: "/")
}

/// 已核对的实物包装。黑胶上的 CD 预设必须重新确认。
public func reviewedPackaging(_ draft: RecordDraft) -> String {
    let name = confirmedPackagingName(draft.version, draft.packaging, catalog: draft.releaseInfo.text("packaging"))
    if recordMedium(draft.releaseInfo) != .vinyl { return name }
    let kind = packagingKind(name)
    return kind == "other" || VINYL_PACKAGING.contains { $0.value == kind } ? name : ""
}

/// 可能为日版，侧标需要明确选择。
public func maybeJapan(_ info: JSONValue) -> Bool { copyRegion(info).split(separator: "/").contains("JP") }

/// 实际保存的侧标，明确的非日版地区默认无侧标。
public func copyObi(_ obi: String, _ info: JSONValue) -> String {
    if ["带侧标", "无侧标", "原无侧标"].contains(obi) { return obi }
    return !copyRegion(info).isEmpty && !maybeJapan(info) ? "无侧标" : ""
}

/// 按表单顺序列出资料缺项。
public func metadataNeeds(_ draft: RecordDraft) -> [Need] {
    let info = draft.releaseInfo
    var needs: [Need] = []
    if !releaseSettled(info) { needs.append(.release) }
    if reportedMedium(info) == nil { needs.append(.medium) }
    if draft.title.trimmed.isEmpty { needs.append(.title) }
    if draft.artist.trimmed.isEmpty { needs.append(.artist) }
    if copyRegion(info).isEmpty { needs.append(.region) }
    if reviewedPackaging(draft).isEmpty { needs.append(.packaging) }
    if copyObi(draft.obi, info).isEmpty { needs.append(.obi) }
    return needs
}

/// 按表单顺序列出买入缺项，金额零算已填写。
public func purchaseNeeds(_ draft: RecordDraft) -> [Need] {
    var needs: [Need] = []
    if draft.price.trimmed.isEmpty { needs.append(.price) }
    if draft.date.trimmed.isEmpty { needs.append(.date) }
    if draft.location.trimmed.isEmpty { needs.append(.location) }
    return needs
}

/// 新增副本的全部缺项。
public func newRecordNeeds(_ draft: RecordDraft, modules: EntryModules) -> [Need] {
    metadataNeeds(draft) + (modules.acquisition ? purchaseNeeds(draft) : [])
        + (modules.circulation && draft.status.isEmpty ? [.status] : [])
}
