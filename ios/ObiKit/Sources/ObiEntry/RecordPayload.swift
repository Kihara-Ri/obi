// 移植 web/src/forms/record/buildPayload.ts 的新增正文，实物照片内嵌供离线重发。
import Foundation
import ObiCore

/// 新增入队前可报告的错误。
public enum RecordEntryError: LocalizedError, Equatable, Sendable {
    /// 仍有缺项或后台工作。
    case incomplete([EntryNeed])
    /// JSON 正文超过服务端 50 MiB 上限。
    case bodyTooLarge

    /// 可直接向用户显示的错误说明。
    public var errorDescription: String? {
        switch self {
        case .incomplete(let needs): "还差：" + needs.map(\.label).joined(separator: "、")
        case .bodyTooLarge: "请求内容为空或超过允许大小"
        }
    }
}

/// 将新增副本草稿编成服务器接受的 JSON。
public enum RecordPayload {
    /// 返回稳定字节，过滤失败照片并重排包装贴图索引。
    public static func newRecord(draft: RecordDraft, photos: [EntryPhoto], modules: EntryModules) throws -> Data {
        var fields = [
            "title": draft.title, "artist": draft.artist, "version": draft.version, "pressing": draft.pressing,
            "obi": copyObi(draft.obi, draft.releaseInfo), "note": draft.note, "noteAlbum": draft.noteAlbum,
            "storage": draft.storage, "status": draft.status.isEmpty
                ? RecordDraft.defaultStatus(modules: modules, currency: draft.currency) : draft.status,
            "actual": "",
        ]
        if modules.acquisition {
            func paying(_ value: String) -> String { draft.currency == .jpy ? roundedYen(value) : value }
            fields.merge([
                "price": paying(draft.price), "date": draft.date, "location": draft.location,
                "currency": draft.currency.rawValue, "fees": draft.fees,
                "buyPostage": paying(draft.buyPostage), "coupon": paying(draft.coupon),
            ]) { _, incoming in incoming }
        } else {
            fields.merge(["price": "", "date": "", "location": "", "currency": "CNY",
                          "fees": "0", "buyPostage": "0", "coupon": "0"]) { _, incoming in incoming }
        }
        let slots = photos.enumerated().compactMap { index, photo -> (Int, Data)? in
            if case .ready(let bytes) = photo.state { return (index, bytes) }
            return nil
        }
        let operations = photos.contains { $0.state == .processing }
        if operations { throw RecordEntryError.incomplete([.photos]) }
        let maxBody = 50 * 1024 * 1024
        let photoBytes = slots.reduce(0) { $0 + ($1.1.count + 2) / 3 * 4 }
        if photoBytes > maxBody { throw RecordEntryError.bodyTooLarge }
        let urls = slots.map { JSONValue.string("data:image/jpeg;base64," + $0.1.base64EncodedString()) }
        let vinyl = recordMedium(draft.releaseInfo) == .vinyl ? cleanVinyl(draft.vinyl) : nil
        var payload = textFields(fields).with("releaseInfo", draft.releaseInfo)
            .with("photos", .array(urls))
            .with("packaging", remapPackagingPhotos(draft.packaging, entries: slots.map { $0.0 }) ?? .null)
            .with("vinyl", vinyl ?? .null)
        if let cover = draft.cover { payload = payload.withText("cover", cover) }
        if let source = draft.coverSource { payload = payload.with("coverSource", source) }
        let bytes = try payload.sortedKeys.encoded()
        if bytes.count > maxBody { throw RecordEntryError.bodyTooLarge }
        return bytes
    }
}
