// 以服务器回执配对待同步副本与正式行，过渡期间保持列表位置。
import ObiCore
import ObiSync
import SwiftUI

struct InventoryEntryRow: View {
    let entry: InventoryEntryItem
    let acquisition: Bool
    let covers: CoverLoader?
    let lastSynced: Date?
    let showPending: () -> Void
    var quantity = 1
    var sharedPhotoCount: Int? = nil

    var body: some View {
        ZStack(alignment: .leading) {
            switch entry.content {
            case .pending(let preview):
                if case .needsAttention = preview.state {
                    Button(action: showPending) { pending(preview, needsAttention: true) }
                        .buttonStyle(.plain)
                        .entryTransition()
                } else {
                    pending(preview, needsAttention: false).entryTransition()
                }
            case .record(let record):
                ShelfLink(copy: record.id, artist: record.record.artist, cover: record.record.cover) {
                    ShelfAlbumRow(record: record.record, covers: covers, lastSynced: lastSynced,
                                  acquisition: acquisition, quantity: quantity, sharedPhotoCount: sharedPhotoCount)
                }
                .navigationLinkIndicatorVisibility(.hidden)
                .entryTransition()
            }
        }
        .ledgerAnimation(value: entry)
    }

    private func pending(_ preview: PendingRecordPreview, needsAttention: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(preview.title).obiType(.body, .semibold)
            if let artist = preview.artist.whenFilled { Text(artist).foregroundStyle(ObiInk.muted) }
            Label(needsAttention ? "需处理" : "待同步",
                  systemImage: needsAttention ? "exclamationmark.circle" : "clock")
                .obiType(.control).foregroundStyle(ObiInk.muted)
                .contentTransition(.opacity)
        }
        .accessibilityElement(children: .combine)
    }
}
