// 委托的三格金额与客户摘要卡、客户切换胶囊，对照 web/src/pages/{ReserveMoney,ReserveSwitcher}.tsx。
import ObiCore
import ObiReserve
import ObiSync
import SwiftUI

struct ReserveMoneyStrip: View {
    let totals: ReserveTotals
    let showsProfit: Bool
    var overall = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 1) {
                cell(overall ? "预计应收" : "应收", ReserveMoneyText.short(totals.receivable))
                cell("定金已收", ReserveMoneyText.short(totals.deposit))
                if showsProfit {
                    cell(overall ? "预计毛利" : "毛利和利润率", totals.profitLine,
                         tone: totals.counted == 0 ? ObiInk.text : totals.profit < 0 ? ObiInk.red : ObiInk.green)
                }
            }
            .background(ObiInk.strongLine.opacity(0.5))
            .clipShape(.rect(cornerRadius: 10))
            let note = totals.note(showsProfit: showsProfit)
            if !note.isEmpty {
                Text(note).obiType(.caption).monospacedDigit().foregroundStyle(ObiInk.muted).entryTransition()
            }
        }
        .contentTransition(.opacity)
        .ledgerAnimation(value: totals)
    }

    private func cell(_ title: String, _ text: String, tone: Color = ObiInk.text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).obiType(.caption).foregroundStyle(ObiInk.muted).lineLimit(1)
            Text(text).obiType(.control, .semibold).monospacedDigit().foregroundStyle(tone)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ObiInk.track)
        .accessibilityElement(children: .combine)
    }
}

/// 全部 + 每位客户，数字是还没交付的张数。
struct ReserveChips: View {
    let people: [ReservePerson]
    let picked: String?
    let pick: (String?) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    chip(nil, "全部", 0)
                    ForEach(people) { person in
                        chip(person.id, person.name, person.items.count { !$0.isLocked }).entryTransition()
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .onChange(of: picked) { _, id in withAnimation(LedgerMotion.layout) { proxy.scrollTo(id ?? "") } }
        }
        .ledgerAnimation(value: picked)
        .accessibilityElement(children: .contain).accessibilityLabel("切换客户")
    }

    private func chip(_ id: String?, _ name: String, _ count: Int) -> some View {
        Button {
            ObiHaptics.tick()
            pick(id)
        } label: {
            HStack(spacing: 6) {
                Text(name).lineLimit(1)
                if count > 0 { Text(count, format: .number).monospacedDigit().opacity(0.7) }
            }
        }
        .buttonStyle(ObiChipStyle(on: picked == id))
        .accessibilityAddTraits(picked == id ? .isSelected : [])
        .id(id ?? "")
    }
}

/// 「全部」里的一位客户：进度、封面、金额，点进去才展开专辑。
struct ReserveSummaryRow: View {
    let person: ReservePerson
    let records: [Record]
    let covers: CoverLoader?
    let lastSynced: Date?
    let showsProfit: Bool
    let open: () -> Void

    var body: some View {
        let waiting = person.items.filter { !$0.isLocked }
        let found = waiting.count { $0.status == .found }
        let meta = waiting.isEmpty ? "没有进行中的委托　累计 \(person.items.count) 张"
            : ["\(waiting.count) 张", found > 0 ? "已找到 \(found)" : "",
               waiting.count > found ? "待找 \(waiting.count - found)" : ""].filter { !$0.isEmpty }.joined(separator: "　")
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(person.name).obiType(.page, .semibold).foregroundStyle(ObiInk.text)
                        Text(meta).obiType(.caption).monospacedDigit().foregroundStyle(ObiInk.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(waiting.prefix(3)) { item in cover(item) }
                    Image(systemName: "chevron.right").obiType(.control, .semibold)
                        .foregroundStyle(ObiInk.faint).accessibilityHidden(true)
                }
                if !waiting.isEmpty {
                    ReserveMoneyStrip(totals: ReserveTotals([person]) { id in records.first { $0.id == id } },
                                      showsProfit: showsProfit)
                }
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func cover(_ item: ReserveItem) -> some View {
        let record = records.first { item.recordID != nil && $0.id == item.recordID }
        return ArtworkView(source: record?.cover.map(ArtworkReference.cover), label: ReservePresentation.rowTitle(item),
                           loader: covers, lastSynced: lastSynced, side: 36, fillSquare: true, catalogSources: item.coverSources)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
