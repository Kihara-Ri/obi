// 包裹与销售单共用网页 AlbumSummary 的封面、详情、艺人入口与金额列。
import ObiCore
import SwiftUI

struct OrderAlbum<MoneyColumn: View>: View {
    let record: Record
    let covers: CoverLoader?
    let lastSynced: Date?
    let iconOnly: Bool
    var flightPage: LedgerPage? = nil
    var quantity = 1
    var sharedPhotoCount: Int? = nil
    @ViewBuilder let money: () -> MoneyColumn
    @Environment(\.dynamicTypeSize) private var size
    @State private var place = UUID().uuidString

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        layout {
            link {
                ArtworkView(source: record.cover.map(ArtworkReference.cover), label: "封面",
                            loader: covers, lastSynced: lastSynced, side: 64)
                    .overlay(alignment: .bottomLeading) { ShelfPhotoFlag(count: sharedPhotoCount ?? record.photoCount, compact: true) }
                    .overlay(alignment: .topLeading) { ShelfQuantityFlag(quantity: quantity, compact: true) }
                    .orderPosition(record: record.id, page: flightPage)
                    .modifier(ShelfCoverSource(id: record.id, place: place))
                    .accessibilityLabel("查看" + (record.title?.whenFilled ?? "专辑"))
            }
            VStack(alignment: .leading, spacing: 2) {
                link {
                    Text(record.title?.whenFilled ?? "未命名专辑").obiType(.album, .semibold).lineSpacing(2)
                        .multilineTextAlignment(.leading).foregroundStyle(ObiInk.text)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                if let artist = record.artist?.whenFilled {
                    ArtistNameLink(name: artist, ink: ObiInk.text).obiType(.album, .bold).frame(minHeight: 24)
                        .underline(pattern: .dot, color: ObiInk.faint).entryTransition()
                }
                ShelfFacts(record: record, iconOnly: iconOnly, order: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
            // 金额窄列与标题顶端对齐，宽度随内容；在途包裹不传金额时整列省略。
            if MoneyColumn.self != EmptyView.self {
                VStack(alignment: .trailing, spacing: 1) { money() }
                    .obiType(.detail).monospacedDigit().foregroundStyle(ObiInk.muted)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: !size.isAccessibilitySize, vertical: true)
                    .padding(.top, size.isAccessibilitySize ? 0 : 2)
                    .contentTransition(.numericText())
            }
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .ledgerAnimation(value: record).ledgerAnimation(value: size)
    }

    @ViewBuilder private func link<Label: View>(@ViewBuilder label: @escaping () -> Label) -> some View {
        if let id = record.id {
            CopyRouteLink(copy: CopyLink(id), cover: record.cover, place: place, label: label).buttonStyle(.plain)
        } else { label() }
    }
}

struct OrderEmpty: View {
    let symbol, title, message, button: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text(symbol).webSize(40).foregroundStyle(ObiInk.faint).accessibilityHidden(true)
            Text(title).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
            Text(message).obiType(.control).foregroundStyle(ObiInk.muted)
            Button(button, action: action).buttonStyle(ObiActionStyle(primary: false))
        }
        .multilineTextAlignment(.center).padding(22).frame(maxWidth: .infinity)
        .shelfInset(14)
    }
}
