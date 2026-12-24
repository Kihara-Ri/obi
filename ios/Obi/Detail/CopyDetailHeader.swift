// 封面就地放大、标题拷贝和喜欢入口，对照 web/src/forms/DetailDrawer.tsx。
import ObiCore
import ObiEntry
import ObiSync
import SwiftUI

struct CopyDetailHeader: View {
    let record: Record
    let model: LedgerModel
    let covers: CoverLoader?

    var body: some View {
        ExpandableArtwork(source: record.cover.map(ArtworkReference.cover), loader: covers,
                          lastSynced: model.lastSynced, landing: record.id.map(CopyLink.init)) {
            VStack(alignment: .leading) {
                let title = CopyDetailPresentation.title(record)
                Text(title ?? "未命名专辑").obiType(.page, .semibold)
                    .contentTransition(.opacity)
                    .modifier(CopyTextMenu(value: title))
                if let artist = record.artist?.whenFilled {
                    ArtistNameLink(name: artist).obiType(.body, .semibold).entryTransition()
                }
                if !subtitle.isEmpty {
                    Text(subtitle).obiType(.control).foregroundStyle(ObiInk.muted).entryTransition()
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let id = record.id, record.status != .trash {
                CopyFavoriteButton(recordID: id, model: model).entryTransition()
            }
        }
    }

    private var subtitle: String {
        let metadata = CopyMetadata(record)
        let date = metadata.isDigitalReference ? nil : metadata.info?.releaseDate
        let year = String((date?.whenFilled ?? record.json["releaseYear"]?.stringValue ?? "").prefix(4))
        return [displayCopyRegion(metadata.info?.json, legacy: record.pressing).whenFilled, year.count == 4 && year.allSatisfy(\.isNumber) ? year : nil,
                metadata.info?.unofficial == "1" ? "非官方" : nil].compactMap { $0 }.joined(separator: " · ")
    }
}

// 库存详情、委托与想要共用同一张封面和同一组信息。只改变排列和尺寸，展开时保留按钮及图片状态。
struct ExpandableArtwork<Content: View>: View {
    let source: ArtworkReference?
    let loader: CoverLoader?
    let lastSynced: Date?
    var catalogSources: [String] = []
    var title: String?
    var side: CGFloat?
    var found = false
    var subdued = false
    var photoCount: Int?
    /// 从列表飞来的封面落在这里。
    var landing: CopyLink?
    @ViewBuilder let content: () -> Content

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ScaledMetric(relativeTo: .body) private var compactSide = 88.0
    @State private var motion = ArtworkMotion()
    @State private var rowWidth: CGFloat = 0

    var body: some View {
        // 原生 List 会先把行高切到终点，再播放内部动画。按同一进度逐帧提交尺寸，避免收起时裁图。
        TimelineView(.animation(paused: motion.start == nil || reduced)) { tick in
            let p = reduced ? motion.target : motion.progress(at: tick.date)
            let stacked = typeSize.isAccessibilitySize
            let move = stacked ? 1 : min(p / 0.3, 1)
            let grow = stacked ? p : max(0, (p - 0.3) / 0.7)
            let small = side ?? min(compactSide, 160)
            let layout = stacked || motion.expanded ? AnyLayout(VStackLayout(alignment: .leading))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            ArtworkLayout(move: move) {
                artwork(side: small + max(0, rowWidth - small) * grow)
                    .opacity(subdued ? 0.55 + 0.45 * p : 1)
                layout { content() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { rowWidth = $0 }
            .onChange(of: p) { _, value in if value == motion.target { motion.start = nil } }
            .ledgerAnimation(value: stacked)
        }
    }

    private func artwork(side: CGFloat) -> some View {
        let expansion = Binding(get: { motion.expanded }, set: { motion.set($0, reduced: reduced) })
        return ArtworkView(source: source, label: title.map { "《\($0)》封面" } ?? "封面",
                           loader: loader, lastSynced: lastSynced, side: side,
                           fillSquare: title != nil, catalogSources: catalogSources, expansion: expansion)
            .modifier(CoverLanding(copy: landing))
            .overlay {
                if found {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(ObiInk.green, lineWidth: 2)
                        .allowsHitTesting(false).entryTransition()
                }
            }
            .overlay(alignment: .bottomLeading) {
                ShelfPhotoFlag(count: photoCount, compact: true).allowsHitTesting(false)
            }
    }
}

private struct ArtworkMotion {
    var start: Date?
    var expanded = false
    var from: CGFloat = 0
    var target: CGFloat { expanded ? 1 : 0 }

    func progress(at date: Date) -> CGFloat {
        guard let start else { return target }
        let t = min(1, max(0, date.timeIntervalSince(start) / 0.34))
        if t == 1 { return target }
        return from + (target - from) * UnitCurve.easeInOut.value(at: t)
    }

    mutating func set(_ value: Bool, reduced: Bool) {
        guard value != expanded else { return }
        let now = Date()
        from = progress(at: now)
        expanded = value
        start = reduced || from == target ? nil : now
    }
}

// 先把信息移到小图下方，再沿左上角放大封面。收起沿原路返回，文字始终避开图片。
private struct ArtworkLayout: Layout {
    let move: CGFloat

    private func frames(width: CGFloat, subviews: Subviews) -> (art: CGRect, info: CGRect) {
        let side = subviews[0].sizeThatFits(.unspecified).width
        let x = (side + 12) * (1 - max(0, move * 2 - 1))
        let down = min(1, move * 2)
        let available = max(0, width - x)
        let height = subviews[1].sizeThatFits(.init(width: available, height: nil)).height
        let top = max(0, (side - height) / 2)
        let art = CGRect(x: 0, y: max(0, (height - side) / 2) * (1 - down), width: side, height: side)
        let info = CGRect(x: x, y: top + (side + 8 - top) * down, width: available, height: height)
        return (art, info)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let (art, info) = frames(width: width, subviews: subviews)
        return CGSize(width: width, height: max(art.maxY, info.maxY))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (art, info) = frames(width: bounds.width, subviews: subviews)
        for (child, rect) in zip(subviews, [art, info]) {
            child.place(at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                        anchor: .topLeading, proposal: ProposedViewSize(rect.size))
        }
    }
}
