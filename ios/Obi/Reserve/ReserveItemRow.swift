// 委托与想要共用的条目和行尾状态，对照 web/src/pages/{ReservationCard,WantedList}.tsx 及 web/src/forms/ReserveStatus.tsx。
import ObiCore
import ObiReserve
import SwiftUI

struct ReserveItemRow: View {
    let target: ReserveTarget
    let grouped: Bool
    var gain: ReserveProfit? = nil
    let record: Record?
    let covers: CoverLoader?
    let lastSynced: Date?
    let waiting: Bool
    let open: () -> Void
    let toggle: () -> Void
    let delete: () -> Void

    var body: some View {
        ExpandableArtwork(source: record?.cover.map(ArtworkReference.cover), loader: covers, lastSynced: lastSynced,
                          catalogSources: target.item.coverSources, title: record?.title ?? ReservePresentation.rowTitle(target.item),
                          side: 52, found: target.item.status == .found, subdued: target.item.isLocked) {
            HStack(spacing: 10) {
                Button(action: open) { ReserveAlbumHeading(item: target.item, grouped: grouped, gain: gain) }
                    .buttonStyle(.plain)
                    .accessibilityHint("打开专辑")
                if target.item.isUnlinked {
                    Button(action: toggle) {
                        ReserveFoundMark(on: !target.item.canMarkFound)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(target.item.canMarkFound ? "找到了" : "\(target.foundLabel)，点一下退回待找")
                    // 系统见到对勾图标会自动报「已选中」，待找的不该这么报。
                    .accessibilityRemoveTraits(target.item.canMarkFound ? .isSelected : [])
                    .disabled(waiting)
                } else {
                    // 只读状态是灰底小标签，和能点的圆圈分开。解除关联在条目详情里点「不是这张」。
                    ReserveBadge(text: ReservePresentation.stateTag(target, record: record),
                                 icon: target.item.isLocked ? .web(.box) : record?.status == .transit ? .web(.navTransit) : nil,
                                 tone: .quiet)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(ReservePresentation.status(target, record: record))
                }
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

/// 能点的勾选圈：空心为待找，实心绿圈打勾为已找到，再点退回。
private struct ReserveFoundMark: View {
    let on: Bool

    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
            .foregroundStyle(on ? ObiInk.panel : ObiInk.faint)
            .frame(width: 30, height: 30)
            .background(on ? ObiInk.green : .clear, in: Circle())
            .overlay { Circle().strokeBorder(on ? ObiInk.green : ObiInk.strongLine, lineWidth: 1.5) }
            .frame(width: 44, height: 44).contentShape(Rectangle())
            .ledgerAnimation(value: on)
    }
}

struct ReserveAlbumHeading: View {
    let item: ReserveItem
    let grouped: Bool
    var gain: ReserveProfit? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ReservePresentation.rowTitle(item)).webSize(WebMetric.album, WebWeight.title)
            let details = ReservePresentation.rowDetail(item, grouped: grouped)
            let deposit = ReservePresentation.rowDeposit(item)
            if !details.isEmpty || deposit != nil {
                let lead = Text(deposit ?? "").foregroundStyle(ObiInk.text).fontWeight(.medium)
                Text("\(lead)\(deposit != nil && !details.isEmpty ? "　" : "")\(details)").webSize(WebMetric.artist).foregroundStyle(ObiInk.muted).entryTransition()
            }
            if let gain {
                Text("毛利 " + gain.line).webSize(WebMetric.artist).monospacedDigit()
                    .foregroundStyle(gain.profit < 0 ? ObiInk.red : ObiInk.green).entryTransition()
            }
            if item.status == .found && item.recordID == nil {
                Text("待入库").obiType(.caption).foregroundStyle(ObiInk.muted).entryTransition()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .contentTransition(.opacity)
    }
}

extension ReserveItem {
    var coverSources: [String] {
        let first = artworkSource
        let fallback = caaSource
        return [first, fallback == first ? nil : fallback].compactMap { $0 }
    }
}
