// 单张与合单共用专辑、逐张价格和费用行，对照 web/src/forms/{SaleForm,SalePrices,SaleCostsForm}.tsx。
import ObiCore
import ObiTrade
import SwiftUI

struct TradeAlbumName: View {
    let record: Record?
    var copyLink: CopyLink?

    var body: some View {
        VStack(alignment: .leading) {
            if let copyLink {
                NavigationLink(value: copyLink) { albumTitle }.buttonStyle(.borderless)
            } else {
                albumTitle
            }
            if let artist = record?.artist?.whenFilled {
                if copyLink != nil {
                    ArtistNameLink(name: artist).entryTransition()
                } else {
                    Text(artist).foregroundStyle(.secondary).contentTransition(.opacity).entryTransition()
                }
            }
            if let label = record?.label?.whenFilled {
                Text(label).obiType(.caption).foregroundStyle(.secondary).contentTransition(.opacity).entryTransition()
            }
        }
        .accessibilityElement(children: copyLink == nil ? .combine : .contain)
        .ledgerAnimation(value: record)
    }

    private var albumTitle: some View {
        Text(TradePresentation.title(record)).obiType(.body, .semibold).contentTransition(.opacity)
    }
}

/// 封面、专辑名，以及艺人、版本标签和成本。对照 web/src/components/AlbumLine.tsx。
struct SaleAlbumLine: View {
    let record: Record?
    let showsCost: Bool
    @Environment(\.tradeContext) private var context

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(source: record?.cover.map(ArtworkReference.cover), label: "封面", loader: context?.covers,
                        lastSynced: context?.ledger.lastSynced, side: 46, radius: 9, fillSquare: true)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(TradePresentation.title(record)).obiType(.album, .semibold).foregroundStyle(ObiInk.text)
                Text(TradePresentation.albumLine(record, showsCost: showsCost))
                    .obiType(.caption).foregroundStyle(ObiInk.muted)
            }
            .contentTransition(.opacity)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: showsCost)
    }
}

/// 合单逐张定价：左边专辑，右边这张的成交价。
struct SalePriceRows: View {
    let entries: [Entry]
    let prices: [String: String]
    let currency: Currency
    let showsCost: Bool
    let editsPrices: Bool
    var reset = 0
    let edit: (String, String) -> Void
    @Environment(\.dynamicTypeSize) private var size

    struct Entry {
        let id: String?
        let record: Record?
    }

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        Section {
            ForEach(entries.indices, id: \.self) { index in
                let entry = entries[index]
                layout {
                    SaleAlbumLine(record: entry.record, showsCost: showsCost)
                    if editsPrices, let id = entry.id {
                        TradeAmountInput(title: "\(TradePresentation.title(entry.record)) 成交价",
                                         currency: currency, integer: currency == .jpy, reset: reset,
                                         value: prices[id] ?? "", edit: { edit(id, $0) })
                            .obiType(.body)
                            .frame(maxWidth: size.isAccessibilitySize ? .infinity : 164)
                            .entryTransition()
                    }
                }
            }
        }
        .ledgerAnimation(value: editsPrices)
    }
}

struct SaleFeeRows: View {
    let costs: SaleFees
    let currency: Currency
    let showsPlatformFee: Bool
    var reset = 0
    let edit: (SaleFees.Field, String) -> Void

    var body: some View {
        ForEach(SaleFees.Field.allCases, id: \.self) { field in
            if field != .fees || showsPlatformFee {
                TradeAmountField(title: TradePresentation.feeTitle(field), currency: currency,
                                 integer: currency == .jpy, placeholder: "0", reset: reset,
                                 value: costs[field], edit: { edit(field, $0) })
                    .entryTransition()
            }
        }
        .ledgerAnimation(value: showsPlatformFee)
    }
}

struct SalePreviewAmounts: View {
    let preview: SalePreview
    let netLabel: String
    let profitLabel: String
    let unknownLabel: String

    var body: some View {
        TradeValue(netLabel, TradePresentation.amount(preview.net))
        if let profit = preview.profit {
            TradeValue(profitLabel, TradePresentation.amount(profit)).entryTransition()
        }
        if preview.hasUnknownCosts {
            Text(unknownLabel).foregroundStyle(.secondary).entryTransition()
        }
    }
}
