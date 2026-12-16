// 封面就地放大、标题拷贝和喜欢入口，对照 web/src/forms/DetailDrawer.tsx。
import ObiCore
import ObiSync
import SwiftUI

struct CopyDetailHeader: View {
    let record: Record
    let model: LedgerModel
    let covers: CoverLoader?

    @Namespace private var coverGeometry
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var compactSide = 88.0
    @State private var expanded = false
    @State private var rowWidth: CGFloat = 0

    var body: some View {
        let stacked = expanded || typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            if record.cover != nil {
                Button { expanded.toggle() } label: { cover }
                    .buttonStyle(.plain)
                    .accessibilityLabel(expanded ? "收起封面" : "放大封面")
            } else {
                cover
            }
            VStack(alignment: .leading) {
                let title = CopyDetailPresentation.title(record)
                Text(title ?? "未命名专辑").font(.headline.bold())
                    .contentTransition(.opacity)
                    .modifier(CopyTextMenu(value: title))
                if let artist = record.artist?.whenFilled {
                    ArtistNameLink(name: artist).font(.subheadline.bold()).entryTransition()
                }
                if !subtitle.isEmpty {
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary).entryTransition()
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let id = record.id, record.status != .trash {
                CopyFavoriteButton(recordID: id, model: model).entryTransition()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { rowWidth = $0 }
        .ledgerAnimation(value: expanded)
        .ledgerAnimation(value: stacked)
        .onChange(of: record.cover) { _, value in if value == nil { expanded = false } }
    }

    private var subtitle: String {
        let metadata = CopyMetadata(record)
        let date = metadata.isDigitalReference ? nil : metadata.info?.releaseDate
        let year = String((date?.whenFilled ?? record.json["releaseYear"]?.stringValue ?? "").prefix(4))
        return [metadata.region, year.count == 4 && year.allSatisfy(\.isNumber) ? year : nil,
                metadata.info?.unofficial == "1" ? "非官方" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private var cover: some View {
        if expanded {
            artwork(side: rowWidth > 0 ? rowWidth : min(compactSide, 160))
                .modifier(coverMatch).transition(.opacity)
        } else {
            artwork(side: min(compactSide, 160)).modifier(coverMatch).transition(.opacity)
        }
    }

    private var coverMatch: CoverGeometry {
        CoverGeometry(namespace: coverGeometry, enabled: !reduceMotion)
    }

    private func artwork(side: CGFloat) -> some View {
        ArtworkView(source: record.cover.map(ArtworkReference.cover), label: "封面",
                    loader: covers, lastSynced: model.lastSynced, side: side)
    }

    private struct CoverGeometry: ViewModifier {
        let namespace: Namespace.ID
        let enabled: Bool

        func body(content: Content) -> some View {
            if enabled { content.matchedGeometryEffect(id: "cover", in: namespace) }
            else { content }
        }
    }
}
