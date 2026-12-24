// 将队列 UUID 与服务器副本 ID 配对，保持待同步行和正式记录的过渡身份。
import Foundation
import ObiCore
import ObiSync

struct InventoryEntryItem: Identifiable, Equatable {
    enum ID: Hashable { case write(UUID), record(CopyLink) }
    enum Content: Equatable { case pending(PendingRecordPreview), record(ShelfEntry) }

    let id: ID
    let content: Content
    var record: Record? { if case .record(let entry) = content { entry.record } else { nil } }

    static func rows(results: [ShelfEntry], pending: [PendingRecordPreview],
                     receipts: [UUID: CopyLink], syncedIDs: Set<CopyLink>) -> [Self] {
        let byRecord = Dictionary(results.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let distinct = Dictionary(pending.map { ($0.id, $0) },
                                  uniquingKeysWith: { live, _ in live })
        let previews = distinct.values.sorted { a, b in
            if a.createdAt == b.createdAt { return a.id.uuidString < b.id.uuidString }
            return a.createdAt > b.createdAt
        }
        var paired: Set<CopyLink> = []
        let first = previews.compactMap { preview -> Self? in
            if let id = receipts[preview.id], syncedIDs.contains(id) {
                guard let record = byRecord[id], paired.insert(id).inserted else { return nil }
                return Self(id: .write(preview.id), content: .record(record))
            }
            return Self(id: .write(preview.id), content: .pending(preview))
        }
        return first + results.filter { !paired.contains($0.id) }.map { Self(id: .record($0.id), content: .record($0)) }
    }
}
