// 包裹里一摞封面和展开后的专辑列表，对照 web/src/components/ShipmentStack/ShipmentStack.tsx。
import ObiFlow
import ObiCore
import ObiShelf
import SwiftUI

/// 展开状态只放在这里，点一下不会重算整张包裹卡片。海外在途的包裹和售出中的合单共用。
struct ShipmentStack<Content: View>: View {
    let records: [Record]
    let page: LedgerPage
    let covers: CoverLoader?
    let lastSynced: Date?
    let content: Content
    @State private var stack: ShipmentStackState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(records: [Record], page: LedgerPage, covers: CoverLoader?, lastSynced: Date?, expanded: Bool = false,
         @ViewBuilder content: () -> Content) {
        self.records = records
        self.page = page
        self.covers = covers
        self.lastSynced = lastSynced
        self.content = content()
        _stack = State(initialValue: ShipmentStackState(expanded: expanded))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 封面、箭头和列表共用一条曲线，高度不会先缩后涨。
            Button { ObiHaptics.tick(); withAnimation(reduceMotion ? nil : LedgerMotion.layout) { stack.toggle() } } label: {
                HStack {
                    ShipmentPile(records: Array(records.prefix(5)), page: page, small: stack.expanded,
                                 covers: covers, lastSynced: lastSynced)
                    if records.count > 5 { Text("+\(records.count - 5)").accessibilityHidden(true).entryTransition() }
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(stack.expanded ? 180 : 0))
                }
                .padding(.horizontal, 4).padding(.vertical, 6).frame(minHeight: 44)
                .foregroundStyle(ObiInk.muted).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(stack.expanded ? "收起专辑列表" : "展开 \(records.count) 张专辑")
            .accessibilityValue(stack.expanded ? "已展开" : "已收起")
            // 保持同一个内容树，让反向操作直接从当前高度收放。
            ObiReveal(open: stack.expanded, keepsContent: true) { content }
        }
        .ledgerAnimation(value: records.map(\.id))
    }
}

extension ShipmentStack where Content == ShipmentAlbums {
    init(copies: [ShipmentCopy], iconOnly: Bool, covers: CoverLoader?, lastSynced: Date?, expanded: Bool,
         focus: CopyLink? = nil, pulse: Bool = false, allRecords: [Record] = []) {
        self.init(records: copies.map(\.record), page: .transit, covers: covers, lastSynced: lastSynced,
                  expanded: expanded) {
            ShipmentAlbums(copies: copies, iconOnly: iconOnly, covers: covers, lastSynced: lastSynced,
                           focus: focus, pulse: pulse, allRecords: allRecords)
        }
    }
}

/// 封面始终按 64 排版，变小只用缩放和位移，动画期间不重新排版。
private struct ShipmentPile: View {
    let records: [Record]
    let page: LedgerPage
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
            ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                ArtworkView(source: record.cover.map(ArtworkReference.cover), label: "封面",
                            loader: covers, lastSynced: lastSynced, side: full, radius: (small ? 4 : 6) / scale)
                    .background { shape.fill(ObiInk.panel).shadow(color: ObiInk.scrim.opacity(0.13), radius: 3 / scale, x: 2 / scale) }
                    .overlay { shape.strokeBorder(ObiInk.line, lineWidth: 1 / scale) }
                    .rotationEffect(.degrees(small ? 0 : Double(index - 2) * 1.2))
                    .scaleEffect(scale, anchor: .topLeading)
                    .offset(x: CGFloat(index) * step, y: small ? 0 : CGFloat(index))
                    .orderPosition(record: record.id, page: page)
                    .zIndex(Double(5 - index))
            }
        }
        .frame(width: side + CGFloat(max(0, records.count - 1)) * step, alignment: .topLeading)
        .modifier(PileHeight(height: side))
        .accessibilityHidden(true)
    }
}

/// 头部高度和下面的列表一样逐帧进布局。直接写 `frame(height:)` 时，列表量行高拿到的是缩小后的终值，
/// 而列表还是 0，整行先矮 32 点再长高，卡片会向上跳一下。
private struct PileHeight: ViewModifier, @MainActor Animatable {
    var height: CGFloat
    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View { content.frame(height: height, alignment: .top) }
}

/// 不接收展开状态，收放时整列原样保留。
struct ShipmentAlbums: View {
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
