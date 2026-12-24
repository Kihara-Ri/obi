// 目录里的一部作品和收藏标记，点开后详情接在下面。未收藏的变淡。
// 对照 web/src/components/ArtistCatalog/{ArtistWorkItem,WorkBadge}.tsx。
import ObiArtist
import SwiftUI

struct ArtistWorkRow: View {
    let page: ArtistPageState
    let work: ArtistWork
    let ownership: ArtistOwnership.Work
    let others: [ArtistCopy]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let picking = page.picking
        let open = page.expanded == work.id && picking == nil
        VStack(alignment: .leading, spacing: 0) {
            Button { page.open(work) } label: { row(picking: picking != nil) }
                .buttonStyle(.plain)
                .disabled(picking.map { !page.canEdit($0) } ?? false)
                .accessibilityValue(picking != nil ? "" : open ? "已展开" : "已收起")
                .accessibilityHint(picking.map { "把《\($0.title)》关联到《\(work.title)》" } ?? "")
            if open {
                ArtistWorkDetails(page: page, work: work, ownership: ownership, others: others)
                    .padding(.bottom, 16).entryTransition()
            }
        }
        .ledgerAnimation(value: open)
        .ledgerAnimation(value: ownership)
        .ledgerAnimation(value: typeSize)
    }

    private func row(picking: Bool) -> some View {
        let badge = ArtistPresentation.badge(ownership)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) :
            AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        return layout {
            ArtistArtworkView(title: work.title, localPath: ownership.copies.compactMap(\.copy.record.cover)
                .first { !$0.isEmpty }, remotePath: work.artworkPath, page: page, side: 56)
                .shadow(color: badge == nil ? .clear : ObiInk.shadowInk, radius: 5, y: 3)
                .opacity(badge == nil ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(work.title).obiType(.row, badge == nil ? .medium : .semibold)
                    .foregroundStyle(badge == nil ? ObiInk.muted : ObiInk.text)
                Text(ArtistPresentation.workMetadata(work)).obiType(.caption).foregroundStyle(ObiInk.muted)
            }
            .multilineTextAlignment(.leading).contentTransition(.opacity)
            .frame(maxWidth: .infinity, alignment: .leading)
            if picking {
                Text("选这部").obiType(.control, .semibold).foregroundStyle(ObiInk.text)
                    .padding(.horizontal, 12).padding(.vertical, 6).background(ObiInk.track, in: Capsule())
                    .fixedSize().entryTransition()
            } else if let badge {
                ArtistWorkBadge(badge: badge, wasOwned: ownership.wasOwned).entryTransition()
            }
        }
        .padding(.vertical, 8).frame(minHeight: 72)
        .contentShape(.rect)
    }
}

/// 已收藏实底、曾收藏描边、待确认虚线，图标和文字也不同，不只靠颜色。
private struct ArtistWorkBadge: View {
    let badge: ArtistPresentation.Badge
    let wasOwned: Bool

    var body: some View {
        let pending = badge.icon == "questionmark"
        let owned = !pending && !wasOwned
        HStack(spacing: 4) {
            Image(systemName: badge.icon).obiType(.detail, .bold).accessibilityHidden(true)
            Text(badge.title).monospacedDigit().contentTransition(.numericText())
        }
        .obiType(.caption, wasOwned ? .medium : .semibold)
        .foregroundStyle(owned ? ObiInk.black : wasOwned ? ObiInk.muted : ObiInk.text)
        .padding(.leading, 8).padding(.trailing, 10).padding(.vertical, 5)
        .background(owned ? ObiInk.yellow : .clear, in: Capsule())
        .overlay {
            Capsule().strokeBorder(owned ? .clear : wasOwned ? ObiInk.strongLine : ObiInk.link,
                                   style: StrokeStyle(lineWidth: pending ? 1.5 : 1, dash: pending ? [3, 2] : []))
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(badge.accessibility)
    }
}
