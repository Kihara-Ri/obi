// 从服务器副本恢复共享表单草稿，对照 web/src/forms/record/context.ts、ReleaseDetails.tsx 和 pickRelease.ts。
import Foundation
import ObiCore

public extension RecordDraft {
    init(record: Record) {
        self.init()
        title = record.title ?? ""
        artist = record.artist ?? ""
        price = record.json.text("price")
        date = record.date ?? ""
        currency = record.currency ?? .cny
        location = record.location ?? ""
        buyPostage = record.json["buyPostage"]?.stringValue ?? "0"
        coupon = record.json["coupon"]?.stringValue ?? "0"
        fees = record.json["fees"]?.stringValue ?? "0"
        version = record.version ?? ""
        packaging = record.packaging
        pressing = record.pressing ?? ""
        obi = record.obi ?? ""
        note = record.note ?? ""
        noteAlbum = record.noteAlbum ?? ""
        storage = record.storage ?? ""
        status = record.json.text("status")
        releaseInfo = record.releaseInfo?.json ?? .emptyObject
        vinyl = record.vinyl
        cover = record.cover
        if let source = record.json["coverSource"], source.objectMembers != nil { coverSource = source }
        if currency == .jpy {
            price = roundedYen(price)
            buyPostage = roundedYen(buyPostage)
            coupon = roundedYen(coupon)
        }
    }
}

public enum EditableReleaseField: String, CaseIterable, Identifiable, Sendable {
    case releaseDate, label, discCount, matrix
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .releaseDate: "发行日期"
        case .label: "厂牌"
        case .discCount: "碟数"
        case .matrix: "内圈刻码"
        }
    }

    public static func fields(for info: JSONValue) -> [Self] {
        isDigitalReference(info) ? [.matrix] : allCases
    }

    public func value(in info: JSONValue) -> String {
        info[self.rawValue]?.stringValue ?? info[self.rawValue]?.intValue.map(String.init) ?? ""
    }
}

public extension RecordEntryModel {
    /// 保留打开表单时的 revision 和照片序号，后续同步不会覆盖编辑中的文字。
    convenience init(record: Record, catalog: CatalogService, modules: EntryModules,
                     isOffline: (@MainActor () -> Bool)? = nil) {
        self.init(catalog: catalog, modules: modules, isOffline: isOffline)
        originalRecord = record
        draft = RecordDraft(record: record)
        photos = Self.existingPhotos(record)
        if record.cover != nil { coverStatus = "使用现有封面" }
        barcode = draft.releaseInfo.text("barcode")
        catalogNumber = draft.releaseInfo.text("catalogNumber")
        mode = !catalogNumber.isEmpty && barcode.isEmpty ? .catalog : .barcode
        verifiedID = identityOf(draft.releaseInfo)
        ask = EntryAsk(medium: reportedMedium(draft.releaseInfo) == nil, region: copyRegion(draft.releaseInfo).isEmpty)
    }

    var metadataEditNeeds: [EntryNeed] {
        var required = metadataNeeds(draft)
        if (verification != .verified || barcode != draft.releaseInfo.text("barcode"))
            && !required.contains(.release) { required.insert(.release, at: 0) }
        if busy || isSearching { required.append(.reading) }
        if coverBusy { required.append(.cover) }
        if photos.contains(where: { $0.state == .processing }) { required.append(.photos) }
        return required
    }

    func editRelease(_ field: EditableReleaseField, value: String) {
        guard originalRecord != nil, field.value(in: draft.releaseInfo) != value else { return }
        draft.releaseInfo = draft.releaseInfo.withText(field.rawValue, value)
    }

    var canFillRelease: Bool { !draft.releaseInfo.text("musicBrainzReleaseId").isEmpty }

    /// 查询已绑定的同一版本，只补缺项。
    func fillRelease() async throws {
        let id = draft.releaseInfo.text("musicBrainzReleaseId")
        guard !busy, !id.isEmpty else { return }
        sequence += 1
        let stamp = sequence
        busy = true
        message = "补全资料中…"
        defer { if sequence == stamp { busy = false } }
        do {
            let incoming = try await catalog.releaseDetails(id: id)
            try Task.checkCancellation()
            guard sequence == stamp, draft.releaseInfo.text("musicBrainzReleaseId") == id else { return }
            let merged = fillMissingRelease(draft.releaseInfo, from: incoming)
            draft.releaseInfo = merged
            barcode = merged.text("barcode")
            catalogNumber = merged.text("catalogNumber")
            if draft.version.isEmpty { draft.version = merged.text("packaging") }
            draft.pressing = copyPressing(merged, legacy: draft.pressing)
            message = "已补全缺失资料，人工修改保持不变"
        } catch {
            guard sequence == stamp else { return }
            message = ""
            throw error
        }
    }

    static func existingPhotos(_ record: Record) -> [EntryPhoto] {
        (0..<max(0, record.photoCount ?? 0)).map { EntryPhoto(state: .existing($0)) }
    }
}

func fillMissingRelease(_ current: JSONValue, from incoming: JSONValue) -> JSONValue {
    let members = (incoming.objectMembers ?? []).filter { member in
        let prior = current[member.key]
        return (prior?.truthy != true || prior?.arrayValues?.isEmpty == true) && member.value.truthy
    }
    return current.overlay(.object(members))
}
