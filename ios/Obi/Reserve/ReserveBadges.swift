// 委托表单里的小标签：状态、版本、张数和定金合计。对照 web/src/pages/ReservationsPage.css 的 .reserve-badge 与 forms/ReserveDeposit.tsx。
import ObiReserve
import SwiftUI

struct ReserveBadge: View {
    enum Tone { case plain, money, unset, done, quiet }
    let text: String
    var icon: ObiGlyph?
    var tone = Tone.plain

    var body: some View {
        HStack(spacing: 3) {
            if let icon { ObiIcon(icon, 12) }
            Text(text).monospacedDigit().contentTransition(.opacity)
        }
        .obiType(.metadata, .medium).foregroundStyle(ink)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(fill, in: Capsule())
        .overlay { if tone == .unset || tone == .done { Capsule().strokeBorder(tone == .done ? ObiInk.green : ObiInk.strongLine) } }
        .fixedSize()
    }

    private var ink: Color {
        switch tone {
        case .plain: ObiInk.text
        case .money: ObiInk.link
        case .unset, .quiet: ObiInk.muted
        case .done: ObiInk.green
        }
    }

    private var fill: Color {
        switch tone {
        case .plain, .quiet: ObiInk.track
        case .money: ObiInk.yellow.opacity(0.2)
        case .unset, .done: .clear
        }
    }
}

/// 「每张定金」「要找的专辑」旁的张数、已填合计和未定张数。
struct ReserveDepositBadges: View {
    let title: String
    let values: [String]
    var legacy: Decimal = 0
    var count: Int?

    var body: some View {
        let filled = values.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let total = filled.compactMap { Decimal(string: $0) }.reduce(legacy, +)
        let unset = values.count - filled.count
        TagLines(gap: 6, centered: true) {
            Text(title).obiSectionTitle()
            if let count, count > 0 { ReserveBadge(text: "\(count) 张").entryTransition() }
            if total > 0 || !filled.isEmpty {
                ReserveBadge(text: TradePresentation.amount(total), tone: .money)
                    .accessibilityLabel("定金合计 \(TradePresentation.amount(total))").entryTransition()
            }
            if unset > 0 {
                ReserveBadge(text: "\(unset) 未定", tone: .unset)
                    .accessibilityLabel("\(unset) 张定金未定").entryTransition()
            }
        }
        .ledgerAnimation(value: values).ledgerAnimation(value: count)
    }
}
