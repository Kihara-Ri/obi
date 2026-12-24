// 行组里的快捷块，对照 web/src/forms/fields.css 的 .chip 与 fields.tsx 的 DateChipsRow。
// 选项少且常用时代替菜单，放不下自动换行，靠右排。
import ObiTrade
import SwiftUI

struct ObiChipStyle: ButtonStyle {
    let on: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.obiType(.filter, on ? .semibold : .medium)
            .foregroundStyle(on ? ObiInk.black : ObiInk.text)
            .padding(.horizontal, 12).frame(minHeight: 34)
            .background(on ? ObiInk.yellow : ObiInk.surface3, in: Capsule())
            .overlay { Capsule().strokeBorder(on ? ObiInk.yellow : ObiInk.line) }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.72 : 1)
            .accessibilityAddTraits(on ? .isSelected : [])
            .ledgerAnimation(value: on)
    }
}

/// 一行放不下就换行，每行默认靠右对齐。
struct ObiWrap: Layout {
    var gap: CGFloat = 7
    var leading = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(proposal.width ?? .infinity, subviews)
        return CGSize(width: rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + gap * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            var x = leading ? bounds.minX : bounds.maxX - row.width
            for index in row.items {
                let size = size(subviews[index], bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .init(size))
                x += size.width + gap
            }
            y += row.height + gap
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func size(_ view: LayoutSubview, _ width: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width <= width ? ideal : view.sizeThatFits(.init(width: width, height: nil))
    }

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = size(subviews[index], width)
            // 留半点余量，避免取整误差多折一行。
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + gap + size.width > width + 0.5 {
                rows.append(Row())
            }
            let last = rows.count - 1
            rows[last].width += (rows[last].items.isEmpty ? 0 : gap) + size.width
            rows[last].height = max(rows[last].height, size.height)
            rows[last].items.append(index)
        }
        return rows
    }
}

/// 今天、昨天、选日期。日历在下一行展开，选定后收起。
struct ObiDateChips: View {
    let title: String
    @Binding var day: String
    /// 可以不填的日期：不出今天、昨天，填了以后能清掉。
    var optional = false
    @State private var choosing = false
    @Environment(ObiPanelRoom.self) private var room: ObiPanelRoom?
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let today = TradeRules.today()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now).map { TradeRules.today(now: $0) }
        let custom = !day.isEmpty && (optional || day != today && day != yesterday)
        LabeledContent {
            ObiWrap {
                if optional {
                    if !day.isEmpty { Button("不约定") { pick("") }.buttonStyle(ObiChipStyle(on: false)).entryTransition() }
                } else {
                    Button("今天") { pick(today) }.buttonStyle(ObiChipStyle(on: day == today))
                }
                if let yesterday, !optional {
                    Button("昨天") { pick(yesterday) }.buttonStyle(ObiChipStyle(on: day == yesterday))
                }
                Button(custom ? Self.short(day) : "选日期") { animate { choosing.toggle() } }
                    .buttonStyle(ObiChipStyle(on: custom)).contentTransition(.opacity)
                    .accessibilityHint(choosing ? "收起日历" : "展开日历")
            }
        } label: { Text(title) }
            .ledgerAnimation(value: day)
            .onChange(of: choosing) { room?.needs(choosing) }
        if choosing {
            DatePicker(title, selection: Binding(
                get: { EntryPurchaseDay.parse(day) ?? .now }, set: { pick(TradeRules.today(now: $0)) }
            ), displayedComponents: .date)
            .datePickerStyle(.graphical).labelsHidden().tint(ObiInk.link).entryTransition()
        }
    }

    static func short(_ day: String) -> String { TradeRules.monthDay(day) }

    private func pick(_ value: String) {
        ObiHaptics.selection(from: day, to: value)
        animate {
            day = value
            choosing = false
        }
    }

    // 日历是列表里的单独一行，增减要用显式动画。
    private func animate(_ change: () -> Void) { withAnimation(reduced ? nil : LedgerMotion.layout, change) }
}
