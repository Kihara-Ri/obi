// 封面网格与列表共享副本入口，对照 web/src/pages/ShelfResults.tsx 和 components/Cards.tsx。
import ObiCore
import SwiftUI

struct ShelfCardGrid<Content: View>: View {
    let records: [Record]
    @ViewBuilder let card: (Record) -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let column = GridItem(.flexible(), alignment: .topLeading)
        LazyVGrid(columns: typeSize.isAccessibilitySize ? [column] : [column, column], alignment: .leading) {
            ForEach(records.compactMap(ShelfEntry.init)) { entry in
                card(entry.record)
                    .entryTransition()
            }
        }
        .ledgerAnimation(value: typeSize)
        .ledgerAnimation(value: records)
        .entryTransition()
    }
}

struct ShelfCard: View {
    let record: Record
    let covers: CoverLoader?
    let lastSynced: Date?
    let acquisition: Bool
    let trading: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                ArtworkView(source: record.cover.map(ArtworkReference.cover), label: "封面",
                            loader: covers, lastSynced: lastSynced, side: geometry.size.width)
                    .accessibilityHidden(true)
            }
            .aspectRatio(1, contentMode: .fit)
            Text(record.title?.whenFilled ?? "未命名专辑").font(.headline).contentTransition(.opacity)
            if let artist = record.artist?.whenFilled {
                Text(artist).foregroundStyle(.secondary).contentTransition(.opacity).entryTransition()
            }
            if acquisition {
                Text(record.cost?.formatted(as: .cny) ?? "—")
                    .accessibilityLabel("成本 \(record.cost?.formatted(as: .cny) ?? "待补")")
                    .monospacedDigit().contentTransition(.numericText()).entryTransition()
            }
            if trading && record.listed == true {
                ShelfListingBadge().entryTransition()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: acquisition)
        .ledgerAnimation(value: trading)
    }
}

extension EnvironmentValues {
    @Entry var showsShelfListingStatus = false
}

struct ShelfListingBadge: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "tag.fill")
                .imageScale(.small)
                .accessibilityHidden(true)
            Text("已上架")
        }
        .font(.caption)
        .foregroundStyle(.tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.tint.opacity(0.12), in: Capsule())
        .fixedSize()
    }
}
