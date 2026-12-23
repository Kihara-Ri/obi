// 单张与合单共用专辑、逐张价格和费用行，对照 web/src/forms/{SaleForm,SalePrices,SaleCostsForm}.tsx。
import ObiCore
import ObiTrade
import SwiftUI

struct TradeAlbumName: View {
    let record: Record?
    var showsCost = false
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
            if showsCost {
                Text(record?.cost.map { "成本 \($0.formatted(as: .cny))" } ?? "成本待补")
                    .obiType(.caption).foregroundStyle(.secondary).contentTransition(.opacity).entryTransition()
            }
        }
        .accessibilityElement(children: copyLink == nil ? .combine : .contain)
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: showsCost)
    }

    private var albumTitle: some View {
        Text(TradePresentation.title(record)).obiType(.body, .semibold).contentTransition(.opacity)
    }
}

struct SalePriceRows: View {
    let entries: [Entry]
    let prices: [String: String]
    let currency: Currency
    let showsCost: Bool
    let editsPrices: Bool
    var reset = 0
    let edit: (String, String) -> Void

    struct Entry {
        let id: String?
        let record: Record?
    }

    var body: some View {
        Section {
            ForEach(entries.indices, id: \.self) { index in
                let entry = entries[index]
                TradeAlbumName(record: entry.record, showsCost: showsCost)
                if editsPrices, let id = entry.id {
                    TradeAmountField(title: "\(TradePresentation.title(entry.record)) 成交价",
                                     currency: currency, integer: currency == .jpy, reset: reset,
                                     value: prices[id] ?? "", edit: { edit(id, $0) })
                        .entryTransition()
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
