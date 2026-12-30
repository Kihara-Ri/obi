// 买入日期共用浮层。只在点选日时提交，翻月和点外部取消都不改草稿。
import SwiftUI

struct PurchaseDayPicker: View {
    let day: String
    let commit: (String) -> Void
    @State private var showing = false

    var body: some View {
        let date = EntryPurchaseDay.parse(day)
        Button { showing = true } label: {
            Text(date?.formatted(.dateTime.year().month().day()) ?? "选日期")
                .obiType(.body)
                .foregroundStyle(ObiInk.link)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(ObiInk.surface3, in: Capsule())
                .contentTransition(.opacity)
                .ledgerAnimation(value: day)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("买入日期")
        .accessibilityValue(day.isEmpty ? "未填写" : day)
        .popover(isPresented: $showing) {
            PurchaseCalendar(initial: date) { value in
                showing = false
                if value != day {
                    ObiHaptics.selection(from: day, to: value)
                    commit(value)
                }
            }
            .padding(12)
            .presentationCompactAdaptation(.popover)
        }
    }
}

struct PurchaseCalendar: UIViewRepresentable {
    let initial: Date?
    let pick: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = Calendar(identifier: .gregorian)
        view.locale = context.environment.locale
        view.tintColor = UIColor(ObiInk.link)
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        view.selectionBehavior = selection
        if let initial {
            let day = view.calendar.dateComponents([.year, .month, .day], from: initial)
            view.setVisibleDateComponents(day, animated: false)
            selection.setSelected(day, animated: false)
        }
        return view
    }

    // 使用浮层提出的可用宽度，避免 UIKit 按整屏固有宽度排版而裁掉周末。
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        let width = min(320, proposal.width ?? 320)
        return CGSize(width: width, height: min(356, proposal.height ?? 356))
    }

    func updateUIView(_ view: UICalendarView, context: Context) {}

    final class Coordinator: NSObject, UICalendarSelectionSingleDateDelegate {
        let picker: PurchaseCalendar
        init(_ picker: PurchaseCalendar) { self.picker = picker }

        // UIKit 把重选当前日表示为取消选中，允许该回调并保留原值。
        func dateSelection(_ selection: UICalendarSelectionSingleDate, canSelectDate day: DateComponents?) -> Bool {
            true
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate day: DateComponents?) {
            let date = day.flatMap { Calendar(identifier: .gregorian).date(from: $0) } ?? picker.initial
            if let date { picker.pick(EntryPurchaseDay.style.format(date)) }
        }
    }
}
