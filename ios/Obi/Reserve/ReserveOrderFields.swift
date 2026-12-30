// 手动填写的专辑与可空约定日期，对照 web/src/forms/{ReserveAlbums,ReservationOrderForm}.tsx。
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
    @Binding var newTitle: UUID?
    let withDeposit: Bool

    var body: some View {
        let numbers = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($0.element.id, $0.offset + 1) })
        ForEach($rows) { $row in
            let id = row.id
            let number = numbers[id] ?? 1
            Section {
                ReserveInputRow(title: "专辑名", value: $row.input.title, prompt: "填写", requestFocus: {
                    guard newTitle == id else { return false }
                    newTitle = nil
                    return true
                })
                ReserveInputRow(title: "艺人", value: $row.input.artist, prompt: "填写")
                ReserveInputRow(title: "版本要求", value: $row.input.requirement, prompt: "选填，如初回限定")
                if withDeposit { ReserveDepositRow(value: $row.input.deposit) }
            } header: {
                HStack {
                    Label("手动填写" + (rows.count > 1 ? " \(number)" : ""), icon: .web(.pen), size: 13)
                        .obiType(.caption).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
                    Spacer()
                    ReserveRemoveButton(label: "移除这条手动填写") { rows.removeAll { $0.id == id } }
                }
                .obiFormMargin(bottom: 4)
            }
            .entryTransition()
        }
    }
}

/// 搜不到时的虚线按钮。
struct ReserveManualButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("手动填写", icon: .web(.pen), size: 15).obiType(.control).foregroundStyle(ObiInk.muted)
                .frame(maxWidth: .infinity, minHeight: 42).contentShape(Rectangle())
                .overlay {
                    RoundedRectangle(cornerRadius: WebMetric.smallRadius)
                        .strokeBorder(ObiInk.strongLine, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
        }
        .buttonStyle(.plain).accessibilityLabel("搜不到？手动填写")
    }
}

struct ReserveRemoveButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").obiType(.control).foregroundStyle(ObiInk.faint)
                .frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.borderless).accessibilityLabel(label)
    }
}

/// 可空的约定日期。日历在下一行展开，选定后收起。
struct ReserveDueField: View {
    @Binding var day: String
    @State private var choosing = false
    @Environment(ObiPanelRoom.self) private var room: ObiPanelRoom?
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        LabeledContent {
            ObiWrap {
                if !day.isEmpty {
                    Button("清除") { pick("") }.buttonStyle(ObiChipStyle(on: false)).entryTransition()
                        .accessibilityLabel("清除约定日期")
                }
                Button(day.isEmpty ? "选日期" : ObiDateChips.short(day)) { animate { choosing.toggle() } }
                    .buttonStyle(ObiChipStyle(on: !day.isEmpty)).contentTransition(.opacity)
                    .accessibilityLabel(day.isEmpty ? "约定日期未定" : "约定日期 \(day)")
                    .accessibilityHint(choosing ? "收起日历" : "展开日历")
            }
        } label: { Text("约定日期（选填）").accessibilityHidden(true) }
            .ledgerAnimation(value: day)
            .onChange(of: choosing) { room?.needs(choosing) }
        if choosing {
            DatePicker("约定日期", selection: Binding(
                get: { EntryPurchaseDay.parse(day) ?? .now }, set: { pick(TradeRules.today(now: $0)) }
            ), displayedComponents: .date)
            .datePickerStyle(.graphical).labelsHidden().tint(ObiInk.link).entryTransition()
        }
    }

    private func pick(_ value: String) {
        ObiHaptics.selection(from: day, to: value)
        animate {
            day = value
            choosing = false
        }
    }

    private func animate(_ change: () -> Void) { withAnimation(reduced ? nil : LedgerMotion.layout, change) }
}
