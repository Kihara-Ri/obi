// 委托与想要共用的条目和行尾状态，对照 web/src/pages/{ReservationCard,WantedList}.tsx 及 web/src/forms/ReserveStatus.tsx。
import ObiCore
import ObiReserve
import SwiftUI

struct ReserveItemRow: View {
    let target: ReserveTarget
    let grouped: Bool
    let record: Record?
    let covers: CoverLoader?
    let lastSynced: Date?
    let waiting: Bool
    let open: () -> Void
    let toggle: () -> Void
    let delete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack {
            Button(action: open) {
                ReserveAlbumHeading(item: target.item, grouped: grouped, covers: covers, lastSynced: lastSynced)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if target.item.isUnlinked {
                Button(action: toggle) {
                    Image(systemName: target.item.canMarkFound ? "circle" : "checkmark.circle.fill")
                        .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(target.item.canMarkFound ? "找到了" : "\(target.foundLabel)，点一下退回待找")
                .disabled(waiting)
            } else {
                Image(systemName: target.item.isLocked ? "shippingbox" : record?.status == .transit ? "airplane" : "checkmark")
                    .accessibilityLabel(ReservePresentation.status(target, record: record))
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if target.item.canDelete && !waiting {
                Button("删除", systemImage: "trash", role: .destructive, action: delete)
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if target.item.isUnlinked && !waiting {
                Button(target.item.canMarkFound ? "找到了" : "还没找到", systemImage: "checkmark", action: toggle)
            }
        }
        .contextMenu {
            Button("打开专辑", action: open)
            if target.item.canDelete && !waiting { Button("删除", role: .destructive, action: delete) }
        }
        .ledgerAnimation(value: target.item)
    }
}

struct ReserveAlbumHeading: View {
    let item: ReserveItem
    let grouped: Bool
    let covers: CoverLoader?
    let lastSynced: Date?
    @ScaledMetric(relativeTo: .body) private var side = 48

    var body: some View {
        HStack(alignment: .top) {
            ArtworkView(source: item.cover.map(ArtworkReference.cover), label: "封面",
                        loader: covers, lastSynced: lastSynced, side: side)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(ReservePresentation.rowTitle(item)).font(.headline)
                let details = ReservePresentation.rowDetail(item, grouped: grouped)
                if !details.isEmpty { Text(details).font(.subheadline).foregroundStyle(.secondary).entryTransition() }
                if item.status == .found && item.recordID == nil {
                    Text("待入库").font(.caption).foregroundStyle(.secondary).entryTransition()
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .contentTransition(.opacity)
        .ledgerAnimation(value: item)
    }
}
