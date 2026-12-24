// 库存与包裹共用副本摘要，库存上架标识对照 web/src/components/Cards.tsx。
import ObiCore
import SwiftUI

struct CopyRow: View {
    let record: Record
    let covers: CoverLoader?
    let lastSynced: Date?
    let amount: String?
    let amountLabel: String

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var thumbSide = 48

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(alignment: .top))
        layout {
            ArtworkView(source: record.cover.map(ArtworkReference.cover), label: "封面",
                        loader: covers, lastSynced: lastSynced, side: thumbSide)
                .accessibilityHidden(true)
                .overlay(alignment: .bottomLeading) { ShelfPhotoFlag(count: record.photoCount, compact: true) }
            CopyRowInfo(record: record, amount: amount, amountLabel: amountLabel)
        }
        .accessibilityElement(children: .combine)
        .contentTransition(.opacity)
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: amount)
        .ledgerAnimation(value: typeSize)
    }
}

struct CopyRowInfo: View {
    let record: Record
    let amount: String?
    let amountLabel: String
    @Environment(\.showsShelfListingStatus) private var showsListingStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.title?.whenFilled ?? "未命名专辑")
                .obiType(.body, .semibold)
            if let artist = record.artist?.whenFilled {
                Text(artist)
                    .foregroundStyle(ObiInk.muted)
            }
            let identifiers = [record.label?.whenFilled, CopyMetadata(record).catalogNumber].compactMap { $0 }
            if !identifiers.isEmpty {
                Text(identifiers.joined(separator: " · "))
                    .obiType(.control)
                    .foregroundStyle(ObiInk.muted)
            }
            if showsListingStatus && record.listed == true {
                ShelfListingBadge().entryTransition()
            }
            if let amount {
                Text(amount)
                    .obiType(.control).monospacedDigit()
                    .foregroundStyle(ObiInk.muted)
                    .accessibilityLabel("\(amountLabel) \(amount == "—" ? "待补" : amount)")
                    .contentTransition(.numericText())
            }
        }
        .ledgerAnimation(value: showsListingStatus)
    }
}
