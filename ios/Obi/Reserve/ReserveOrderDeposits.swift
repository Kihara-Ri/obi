// 新委托的客户输入和编辑委托的逐张定金，对照 web/src/forms/{ReservationOrderForm,ReserveDeposit}.tsx。
import ObiCore
import ObiReserve
import ObiSync
import SwiftUI

/// 直接输入称呼，已有客户给出快捷块。同名客户由服务端沿用。
struct ReserveCustomerField: View {
    @Binding var name: String
    let people: [ReservePerson]

    private var matches: [String] {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = people.map(\.name).filter { text.isEmpty || ($0 != text && $0.localizedStandardContains(text)) }
        return Array(names.prefix(6))
    }

    var body: some View {
        ReserveInputRow(title: "客户", value: $name, prompt: "例如：小林")
        if !matches.isEmpty {
            ObiWrap {
                ForEach(matches, id: \.self) { match in
                    Button(match) { name = match }.buttonStyle(ObiChipStyle(on: false)).entryTransition()
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityElement(children: .contain).accessibilityLabel("已有客户")
            .ledgerAnimation(value: matches).entryTransition()
        }
    }
}

struct ReserveOrderDeposits: View {
    let items: [ReserveItem]
    let legacy: Decimal
    @Binding var values: [String: String]
    let model: LedgerModel
    @Environment(\.coverLoader) private var covers

    var body: some View {
        // 交付过而没有逐张定金的旧委托不算「未定」。
        let counted = items.filter { !$0.isLocked || $0.deposit != nil }.map { values[$0.id] ?? "" }
        Section {
            ReserveGroupedRows(items: items) { item, grouped in
                let record = item.recordID.flatMap { id in model.snapshot.records.lazy.map(Record.init).first { $0.id == id } }
                ExpandableArtwork(source: record?.cover.map(ArtworkReference.cover), loader: covers,
                                  lastSynced: model.lastSynced, catalogSources: item.coverSources,
                                  title: ReservePresentation.rowTitle(item), side: 44) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ReservePresentation.rowTitle(item)).obiType(.album, .semibold)
                        if item.isLocked {
                            Label("已交付 · 已抵扣", systemImage: "checkmark").obiType(.caption).foregroundStyle(ObiInk.green)
                            if let deposit = item.deposit {
                                Text("定金 \(deposit.formatted(as: .cny))").obiType(.caption).foregroundStyle(ObiInk.muted)
                            }
                        } else {
                            let detail = [item.title.isEmpty || grouped ? "" : item.artist, item.year ?? ""].filter { !$0.isEmpty }
                            if !detail.isEmpty {
                                Text(detail.joined(separator: " · ")).obiType(.caption).foregroundStyle(ObiInk.muted)
                            }
                            ReserveDepositRow(value: Binding(get: { values[item.id] ?? "" }, set: { values[item.id] = $0 }))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } header: {
            ReserveDepositBadges(title: "每张定金", values: counted, legacy: legacy).obiFormMargin(bottom: 6)
        }
    }
}
