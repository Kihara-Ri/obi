// 包裹里一摞封面和展开后的专辑列表，对照 web/src/components/ShipmentStack/ShipmentStack.tsx。
import ObiFlow
import ObiCore
import ObiShelf
import SwiftUI

/// 展开状态只放在这里，点一下不会重算整张包裹卡片。
struct ShipmentStack: View {
    let copies: [ShipmentCopy]
    let iconOnly: Bool
    let covers: CoverLoader?
    let lastSynced: Date?
    let focus: CopyLink?
    let pulse: Bool
    let allRecords: [Record]
    @State private var stack: ShipmentStackState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(copies: [ShipmentCopy], iconOnly: Bool, covers: CoverLoader?, lastSynced: Date?, expanded: Bool,
         focus: CopyLink? = nil, pulse: Bool = false, allRecords: [Record] = []) {
        self.copies = copies
        self.iconOnly = iconOnly
        self.covers = covers
        self.lastSynced = lastSynced
        self.focus = focus
        self.pulse = pulse
        self.allRecords = allRecords
        _stack = State(initialValue: ShipmentStackState(expanded: expanded))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 封面、箭头和列表共用一条曲线，高度不会先缩后涨。
            Button { withAnimation(reduceMotion ? nil : LedgerMotion.layout) { stack.toggle() } } label: {
                HStack {
                    ShipmentPile(copies: Array(stack.preview(in: copies)), small: stack.expanded,
                                 covers: covers, lastSynced: lastSynced)
                    let remaining = stack.remaining(in: copies)
                    if remaining > 0 { Text("+\(remaining)").accessibilityHidden(true).entryTransition() }
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(stack.expanded ? 180 : 0))
                }
                .padding(.horizontal, 4).padding(.vertical, 6).frame(minHeight: 44)
                .foregroundStyle(ObiInk.muted).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(stack.expanded ? "收起专辑列表" : "展开 \(copies.count) 张专辑")
            .accessibilityValue(stack.expanded ? "已展开" : "已收起")
            // 保持同一个内容树，让反向操作直接从当前高度收放。
            ShipmentAlbums(copies: copies, iconOnly: iconOnly, covers: covers, lastSynced: lastSynced,
                           focus: focus, pulse: pulse, allRecords: allRecords)
                .geometryGroup()
                .frame(height: stack.expanded ? nil : 0, alignment: .top)
                .clipped().opacity(stack.expanded ? 1 : 0)
                .allowsHitTesting(stack.expanded).accessibilityHidden(!stack.expanded)
        }
        .ledgerAnimation(value: copies.map(\.record.id))
    }
}

/// 封面始终按 64 排版，变小只用缩放和位移，动画期间不重新排版。
private struct ShipmentPile: View {
    let copies: [ShipmentCopy]
    let small: Bool
    let covers: CoverLoader?
    let lastSynced: Date?
    private let full: CGFloat = 64

    var body: some View {
        let side: CGFloat = small ? 28 : full
        let scale = side / full
        let step: CGFloat = small ? 10 : 22
        // 缩放后的圆角和描边与展开前后的目标尺寸一致。
        let shape = RoundedRectangle(cornerRadius: (small ? 4 : 6) / scale)
        ZStack(alignment: .topLeading) {
            ForEach(Array(copies.enumerated()), id: \.element.record.id) { index, copy in
                ArtworkView(source: copy.record.cover.map(ArtworkReference.cover), label: "封面",
                            loader: covers, lastSynced: lastSynced, side: full, radius: (small ? 4 : 6) / scale)
                    .background { shape.fill(ObiInk.panel).shadow(color: ObiInk.scrim.opacity(0.13), radius: 3 / scale, x: 2 / scale) }
                    .overlay { shape.strokeBorder(ObiInk.line, lineWidth: 1 / scale) }
                    .rotationEffect(.degrees(small ? 0 : Double(index - 2) * 1.2))
                    .scaleEffect(scale, anchor: .topLeading)
                    .offset(x: CGFloat(index) * step, y: small ? 0 : CGFloat(index))
                    .orderPosition(record: copy.record.id, page: .transit)
                    .zIndex(Double(5 - index))
            }
        }
        .frame(width: side + CGFloat(max(0, copies.count - 1)) * step, height: side, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// 不接收展开状态，收放时整列原样保留。
private struct ShipmentAlbums: View {
    let copies: [ShipmentCopy]
    let iconOnly: Bool
    let covers: CoverLoader?
    let lastSynced: Date?
    let focus: CopyLink?
    let pulse: Bool
    let allRecords: [Record]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(StockLots.groups(copies.map(\.record), scope: .shipment)) { group in
                let record = group.records.first { $0.id.map(CopyLink.init) == focus } ?? group.representative
                let focused = record.id.map(CopyLink.init) == focus && focus != nil
                album(record, group: group, focused: focused).id(CopyLink(record.id ?? group.id))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .ledgerAnimation(value: copies)
    }

    @ViewBuilder private func album(_ record: Record, group: StockLotGroup, focused: Bool) -> some View {
        let photo = StockLots.photoSource(for: record, among: allRecords)
        let row = VStack(alignment: .leading, spacing: 4) {
            OrderAlbum(record: record, covers: covers, lastSynced: lastSynced, iconOnly: iconOnly,
                       quantity: group.records.count, sharedPhotoCount: photo.photoCount) { EmptyView() }
            if group.records.count > 1 {
                // 封面只显示一次；每张打印编号仍可单独点击进入实际副本。
                DisclosureGroup("查看 \(group.records.count) 张编号") {
                    ForEach(group.records, id: \.id) { member in
                        if let id = member.id {
                            NavigationLink(value: CopyLink(id)) {
                                Text(member.label ?? member.title ?? "专辑").obiType(.control)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
                            }
                        }
                    }
                }
                .obiType(.caption).foregroundStyle(ObiInk.muted)
                .padding(.leading, 74)
            }
        }
        if focused {
            VStack(alignment: .leading, spacing: 4) {
                Text("当前唱片").obiType(.caption, .semibold).foregroundStyle(ObiInk.link)
                row
            }
            .padding(6)
            .background(pulse ? ObiInk.yellow.opacity(0.22) : ObiInk.wash, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(ObiInk.link, lineWidth: pulse ? 2 : 1).allowsHitTesting(false) }
        } else { row }
    }
}
