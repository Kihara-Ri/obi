// 只保存用户输入与完成压缩的照片，不恢复网络任务、候选列表或临时授权。
import Foundation
import ObiCore

public struct EntryCheckpoint: Codable, Equatable, Sendable {
    public let draft: RecordDraft
    public let photos: [EntryPhoto]
    public let revision: Int?
    public let modules: EntryModules
    public let title: String
    public let number: String
    let barcode: String
    let catalog: String
    let medium: String
    let mode: String
    let verified: Bool
    let askMedium: Bool
    let askRegion: Bool
    let verifiedID: String
    let keptIdentity: JSONValue

    @MainActor public init(_ model: RecordEntryModel, title: String = "", number: String = "") {
        draft = model.draft
        revision = model.originalRecord?.revision
        modules = model.modules
        photos = model.photos.map {
            guard $0.state == .processing else { return $0 }
            var failed = $0; failed.state = .failed("照片处理未完成，请重新添加"); return failed
        }
        self.title = title
        self.number = number
        barcode = model.barcode
        catalog = model.catalogNumber
        medium = model.lookupMedium.rawValue
        mode = model.mode.rawValue
        verified = model.verification == .verified
        askMedium = model.ask.medium
        askRegion = model.ask.region
        verifiedID = model.verifiedID
        keptIdentity = model.keptIdentity
    }
}

public extension RecordEntryModel {
    @discardableResult func restoreCheckpoint(_ saved: EntryCheckpoint) -> Bool {
        guard saved.revision == originalRecord?.revision, saved.modules == modules, saved.photos.count <= 9 else { return false }
        cancelSearch()
        draft = saved.draft
        photos = saved.photos
        barcode = saved.barcode
        catalogNumber = saved.catalog
        mode = QueryKind(rawValue: saved.mode) ?? .barcode
        lookupMedium = LookupMedium(rawValue: saved.medium) ?? .auto
        verification = saved.verified ? .verified : .failed
        ask = EntryAsk(medium: saved.askMedium, region: saved.askRegion)
        verifiedID = saved.verifiedID
        keptIdentity = saved.keptIdentity
        return true
    }

    /// 冲突后只追加用户明确选择的新照片，保留服务器照片及包装索引。
    func appendRecoveredPhotos(_ images: [Data]) -> Bool {
        guard !images.isEmpty, images.count + photos.count <= 9 else { return false }
        photos += images.map { EntryPhoto(state: .ready($0)) }
        return true
    }
}
