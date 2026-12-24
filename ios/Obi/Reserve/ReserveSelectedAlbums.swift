// 已选的作品，按艺人整理，给客户找的可以逐张填定金。对照 web/src/forms/ReserveAlbums.tsx。
import ObiCatalog
import ObiSync
import SwiftUI

struct ReserveSelectedAlbums: View {
    @Binding var selection: ReserveCatalogSelection
    let model: LedgerModel
    let withDeposit: Bool
    @Environment(\.coverLoader) private var covers

    var body: some View {
        ReserveGroupedRows(items: selection.picks) { pick, grouped in
            let sources = [pick.album.cover, pick.album.caaURL?.absoluteString].compactMap { $0 }.filter { !$0.isEmpty }
            ExpandableArtwork(source: nil, loader: covers, lastSynced: model.lastSynced,
                              catalogSources: sources, title: pick.album.title, side: 44) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pick.album.title).obiType(.album, .semibold)
                            let subtitle = [grouped ? "" : pick.artist, pick.album.year].filter { !$0.isEmpty }
                            if !subtitle.isEmpty {
                                Text(subtitle.joined(separator: " · ")).obiType(.caption).foregroundStyle(ObiInk.muted)
                            }
                        }
                        Spacer(minLength: 0)
                        ReserveRemoveButton(label: "移除《\(pick.album.title)》") { selection.toggle(pick.album) }
                    }
                    if withDeposit {
                        ReserveDepositRow(value: Binding(get: { pick.deposit }, set: { selection.updateDeposit($0, for: pick.id) }))
                    }
                }
            }
            .entryTransition()
        }
    }
}
