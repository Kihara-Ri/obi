// 封面网格与列表共享副本入口，对照 web/src/pages/ShelfResults.tsx 和 components/Cards.tsx。
import ObiCore
import ObiCatalog
import ObiEntry
import SwiftUI

struct ShelfCard: View {
    let record: Record
    let covers: CoverLoader?
    let lastSynced: Date?
    let acquisition: Bool
    let trading: Bool
    let circulation: Bool
    /// 回收站里的艺人名不能点，不画下划线。
    var linksArtist = true
    var quantity = 1
    var sharedPhotoCount: Int? = nil
    @Environment(\.reserveHolds) private var holds

    var body: some View {
        let hold = record.id.flatMap { holds[$0] }
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay {
                    GeometryReader { geometry in
                        ArtworkView(source: record.cover.map(ArtworkReference.cover), label: "封面",
                                    loader: covers, lastSynced: lastSynced, side: geometry.size.width, radius: 0, fillSquare: true)
                            .modifier(ShelfCoverFrame(id: record.id, cover: record.cover, display: .cards))
                            .modifier(ShelfCoverSource(id: record.id))
                            .accessibilityHidden(true)
                            .overlay(alignment: .topLeading) {
                                ObiWrap(gap: 4, leading: true) {
                                    if circulation && record.status == .overseas { Text("海外").obiBadge(ObiInk.blue) }
                                    if trading && record.listed == true { Text("✓ 已上架").obiType(.tag, .semibold).foregroundStyle(.white).padding(.horizontal, 8).frame(height: 21).background(ObiInk.green, in: Capsule()) }
                                    if record.cover?.whenFilled == nil { Text("待抓取").obiBadge(ObiInk.muted) }
                                    if let hold { ReserveTag(hold: hold, style: .cover).entryTransition() }
                                }.padding(8)
                            }
                            .overlay(alignment: .bottomLeading) { ShelfPhotoFlag(count: sharedPhotoCount ?? record.photoCount, compact: false) }
                            .overlay(alignment: .bottomTrailing) { ShelfQuantityFlag(quantity: quantity, compact: false) }
                    }
                }
                .layoutPriority(1)
            VStack(alignment: .leading, spacing: 5) {
                Text(record.title?.whenFilled ?? "未命名专辑").obiType(.control, .semibold).lineLimit(2)
                Divider()
                if let artist = record.artist?.whenFilled { Text(artist).obiType(.album, .bold).underline(linksArtist, pattern: .dot, color: ObiInk.faint).lineLimit(2).shelfArtist(artist) }
                ShelfFacts(record: record, card: true)
                if acquisition {
                    Spacer(minLength: 6)
                    let payment = ShelfPayment(record)
                    HStack(spacing: 4) {
                        Text(payment.paid).obiType(.control, .bold)
                        if let converted = payment.converted {
                            Text(converted).foregroundStyle(ObiInk.muted).obiType(.detail)
                        }
                    }.contentTransition(.numericText())
                }
            }.foregroundStyle(ObiInk.text).padding(10)

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: quantity)
        .ledgerAnimation(value: hold)
        .ledgerAnimation(value: acquisition)
        .ledgerAnimation(value: trading)
    }
}

extension EnvironmentValues {
    @Entry var showsShelfListingStatus = false
}

// Cards.tsx 的相机角标，零照片不占位。
struct ShelfPhotoFlag: View {
    let count: Int?
    let compact: Bool

    var body: some View {
        if let count, count > 0 {
            HStack(spacing: 3) {
                Image(systemName: "camera")
                Text(String(count)).monospacedDigit().contentTransition(.opacity)
            }
            .font(.system(size: compact ? 10 : 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 4 : 7).padding(.vertical, 2)
            .background(.black.opacity(0.92), in: Capsule())
            .padding(compact ? 3 : 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("有 \(count) 张实物照片")
            .entryTransition()
        }
    }
}

// 独立封面角标；不能进入标题/版本/金额布局，照片和数量各占一个角。
struct ShelfQuantityFlag: View {
    let quantity: Int
    let compact: Bool

    var body: some View {
        if quantity > 1 {
            Text("×\(quantity)")
                .font(.system(size: compact ? 10 : 12, weight: .semibold))
                .monospacedDigit().foregroundStyle(.white)
                .padding(.horizontal, compact ? 5 : 7).padding(.vertical, 2)
                .background(.black, in: Capsule()).padding(compact ? 3 : 8)
                .accessibilityLabel("库存 \(quantity) 张")
                .allowsHitTesting(false).entryTransition()
        }
    }
}

struct ShelfListingBadge: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "tag.fill")
                .imageScale(.small)
                .accessibilityHidden(true)
            Text("已上架")
        }
        .obiType(.caption)
        .foregroundStyle(.tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.tint.opacity(0.12), in: Capsule())
        .fixedSize()
    }
}

struct ShelfAlbumRow: View {
    let record: Record
    let covers: CoverLoader?
    let lastSynced: Date?
    let acquisition: Bool
    var quantity = 1
    var sharedPhotoCount: Int? = nil
    @Environment(\.showsShelfListingStatus) private var trading
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.reserveHolds) private var holds

    var body: some View {
        let hold = record.id.flatMap { holds[$0] }
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        layout {
            ArtworkView(source: record.cover.map(ArtworkReference.cover), label: "封面",
                        loader: covers, lastSynced: lastSynced, side: WebMetric.cover, fillSquare: true)
                .modifier(ShelfCoverFrame(id: record.id, cover: record.cover, display: .list))
                .modifier(ShelfCoverSource(id: record.id))
                .accessibilityHidden(true)
                .overlay(alignment: .bottomLeading) { ShelfPhotoFlag(count: sharedPhotoCount ?? record.photoCount, compact: true) }
                .overlay(alignment: .topLeading) { ShelfQuantityFlag(quantity: quantity, compact: true) }
                .overlay(alignment: .topTrailing) {
                    if trading && record.listed == true {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(ObiInk.panel).frame(width: WebMetric.listedSide, height: WebMetric.listedSide)
                            .background(ObiInk.green, in: Circle())
                            .overlay { Circle().strokeBorder(ObiInk.page, lineWidth: 2) }
                            .offset(x: -WebMetric.listedOffset, y: WebMetric.listedOffset).accessibilityLabel("已上架").entryTransition()
                    }
                }
            VStack(alignment: .leading, spacing: 6) {
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.title?.whenFilled ?? "未命名专辑").webSize(WebMetric.album, WebWeight.title)
                            .lineLimit(type.isAccessibilitySize ? nil : 2)
                        if let artist = record.artist?.whenFilled { Text(artist).webSize(WebMetric.artist, WebWeight.button).lineLimit(type.isAccessibilitySize ? nil : 1).shelfArtist(artist) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if acquisition {
                        let payment = ShelfPayment(record)
                        VStack(alignment: .trailing, spacing: 2) {
                            HStack(spacing: 4) {
                                Text("买入").obiType(.detail).foregroundStyle(ObiInk.muted)
                                Text(payment.paid).obiType(.body, .bold)
                            }
                            if let converted = payment.converted {
                                Text(converted).obiType(.detail).foregroundStyle(ObiInk.muted)
                            }
                        }.fixedSize(horizontal: !type.isAccessibilitySize, vertical: true).contentTransition(.numericText())
                    }
                }
                ShelfFacts(record: record)
                if let hold { ReserveTag(hold: hold).entryTransition() }
            }
        }
        .foregroundStyle(ObiInk.text).accessibilityElement(children: .combine)
        .ledgerAnimation(value: record).ledgerAnimation(value: quantity).ledgerAnimation(value: hold).ledgerAnimation(value: type)
    }
}
