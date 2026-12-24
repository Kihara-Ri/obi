// 库存结果与同步队列交接。
import ObiCore
import ObiEntry
import ObiFlow
import ObiSync

extension InventoryView {
    func entryRows(for visible: [Record]) -> [InventoryEntryItem] {
        let handoffs = model.newRecordHandoffs
        let previews = model.pendingNewRecords
        return cache.rows(previews: previews, handoffs: handoffs) {
            makeRows(for: visible, previews: previews, handoffs: handoffs)
        }
    }

    private func makeRows(for visible: [Record], previews: [PendingRecordPreview],
                          handoffs: [NewRecordHandoff]) -> [InventoryEntryItem] {
        let syncedIDs: Set<CopyLink> = handoffs.isEmpty ? [] : Set(model.snapshot.records.compactMap {
            $0["id"]?.stringValue.map(CopyLink.init)
        })
        let receipts = Dictionary(uniqueKeysWithValues: handoffs.map { ($0.preview.id, CopyLink($0.recordID)) })
        return InventoryEntryItem.rows(results: visible.compactMap(ShelfEntry.init),
                                       pending: previews + handoffs.map(\.preview),
                                       receipts: receipts, syncedIDs: syncedIDs)
    }

    func displayedQueue(trading: Bool) -> [PendingOperation] {
        let queue = FlowQueuePresentation.operations(
            model.pending, paths: ["/api/bulk", "/api/shipments", "/api/shipment-update", "/api/listing/details"])
        guard !trading else { return queue }
        let listing = Set(ListingPresentation.operations(queue).map(\.id))
        return queue.filter { !listing.contains($0.id) }
    }
}
