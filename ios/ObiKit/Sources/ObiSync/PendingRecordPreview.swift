// 从新增写入的固定正文提取库存预览，不改账本副本或队列状态。
import Foundation

/// 库存页可展示的本地待同步副本。
public struct PendingRecordPreview: Equatable, Identifiable, Sendable {
    /// 对应的写操作标识。
    public let id: UUID
    /// 队列写入时间，待同步和回执行沿用同一排序。
    public let createdAt: Date
    /// 专辑名。
    public let title: String
    /// 艺人。
    public let artist: String
    /// 入库位置。
    public let status: String
    /// 唱片编号。
    public let catalogNumber: String
    /// 实物照片张数。
    public let photoCount: Int
    /// 是否标为待核对，数字参考也算待核对。
    public let pendingRelease: Bool
    /// 当前队列状态。
    public let state: PendingState

    fileprivate init?(_ operation: PendingOperation) {
        guard !operation.state.recordAlreadySaved, operation.path == "/api/records",
              let data = try? operation.fields?.encoded(),
              let payload = try? JSONDecoder().decode(NewRecordBody.self, from: data)
        else { return nil }
        id = operation.id
        createdAt = operation.createdAt
        title = payload.title
        artist = payload.artist
        status = payload.status
        catalogNumber = payload.info?.catalogNumber ?? ""
        photoCount = payload.photoCount
        pendingRelease = payload.info?.needsReview ?? false
        state = operation.state
    }
}

/// 服务器确认新增后的库存交接信息，保留原队列行身份直到同步到正式副本。
public struct NewRecordHandoff: Equatable, Sendable {
    /// 原待发记录摘要。
    public let preview: PendingRecordPreview
    /// 服务器在写回执中分配的副本 ID。
    public let recordID: String
}

extension LedgerModel {
    /// 按入队顺序读取尚未完成的新增副本，跳过编辑请求和无法解析的正文。
    public var pendingNewRecords: [PendingRecordPreview] {
        pending.compactMap(PendingRecordPreview.init)
    }

    func acceptNewRecordReceipt(_ operation: PendingOperation, body: Data) -> String? {
        guard operation.path == "/api/records",
              let receipt = try? JSONDecoder().decode(NewRecordReceipt.self, from: body),
              receipt.ids.count == 1, let id = receipt.ids.first, !id.isEmpty else { return nil }
        if let preview = PendingRecordPreview(operation) {
            newRecordHandoffs.removeAll { $0.preview.id == preview.id }
            newRecordHandoffs.append(.init(preview: preview, recordID: id))
        }
        return id
    }
}

private struct NewRecordReceipt: Decodable {
    let ids: [String]
}

private struct NewRecordBody: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, title, artist, status, photos, releaseInfo
    }

    struct ReleaseInfo: Decodable {
        let catalogNumber: String?
        let pendingRelease: String?
        let catalogKind: String?
        let itunesId: String?
        let deezerId: String?

        var needsReview: Bool {
            pendingRelease == "1" || catalogKind == "digital"
                || !(itunesId ?? "").isEmpty || !(deezerId ?? "").isEmpty
        }
    }

    let title: String
    let artist: String
    let status: String
    let photoCount: Int
    let info: ReleaseInfo?

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        if fields.contains(.id) {
            throw DecodingError.dataCorruptedError(forKey: .id, in: fields, debugDescription: "这是一项编辑操作")
        }
        title = try fields.decode(String.self, forKey: .title)
        artist = try fields.decodeIfPresent(String.self, forKey: .artist) ?? ""
        status = try fields.decodeIfPresent(String.self, forKey: .status) ?? ""
        info = try fields.decodeIfPresent(ReleaseInfo.self, forKey: .releaseInfo)
        // 预览只要张数。
        photoCount = fields.contains(.photos) ? try fields.nestedUnkeyedContainer(forKey: .photos).count ?? 0 : 0
    }
}
