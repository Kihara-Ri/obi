// 多张手填与可空约定日期，对照 web/src/forms/{ReserveAlbums,ReservationOrderForm}.tsx。
import ObiReserve
import ObiTrade
import SwiftUI

struct ReserveManualRow: Identifiable, Equatable, ReserveArtistEntry {
    let id = UUID()
    var input = ReserveAlbumInput()

    var artist: String { input.artist }
}

struct ReserveManualAlbums: View {
    @Binding var rows: [ReserveManualRow]
    let withDeposit: Bool

    var body: some View {
        let numbers = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($0.element.id, $0.offset + 1) })
        // R03 可把公开目录选中项转为 ReserveAlbumInput，再复用同一提交入口。
        ForEach($rows) { $row in
            let id = row.id
            let number = numbers[id] ?? 1
            Section {
                ReserveInputRow(title: "专辑名", value: $row.input.title, prompt: "填写")
                ReserveInputRow(title: "艺人", value: $row.input.artist, prompt: "填写")
                ReserveInputRow(title: "版本要求", value: $row.input.requirement, prompt: "选填")
                if withDeposit { ReserveDepositRow(value: $row.input.deposit) }
                ReserveInputRow(title: "备注", value: $row.input.note, prompt: "选填", axis: .vertical)
            } header: {
                HStack {
                    Text("第 \(number) 张").contentTransition(.numericText())
                    Spacer()
                    Button(role: .destructive) { rows.removeAll { $0.id == id } } label: {
                        Image(systemName: "xmark.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("移除第 \(number) 张")
                }
            }
            .entryTransition()
        }
        Section {
            Button("再加一张", systemImage: "plus") { rows.append(.init()) }
        }
    }
}

struct ReserveDueField: View {
    @Binding var day: String
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            DatePicker("约定日期", selection: Binding(
                get: { EntryPurchaseDay.parse(day) ?? .now },
                set: { day = TradeRules.today(now: $0) }
            ), displayedComponents: .date)
            .datePickerStyle(.graphical)
            .entryTransition()
            if day.isEmpty {
                Button("设为今天") { day = TradeRules.today() }
                    .entryTransition()
            } else {
                Button("清除约定日期") { day = ""; expanded = false }
                    .entryTransition()
            }
        } label: {
            TradeValue("约定日期（选填）", day.isEmpty ? "未定" : day)
        }
        .ledgerAnimation(value: expanded)
        .ledgerAnimation(value: day)
    }
}
