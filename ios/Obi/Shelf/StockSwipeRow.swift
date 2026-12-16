// 对照 SwipeRow.tsx 和 SwipeRow.css。操作留在行后，拖动只平移内容。
import SwiftUI

struct StockSwipeDistance {
    let width: CGFloat

    func offset(open: Bool, translation: CGFloat) -> CGFloat {
        let x = translation - (open ? width : 0)
        if x < -width { return -width + (x + width) / 3 }
        return x > 0 ? x / 3 : x
    }

    func settlesOpen(open: Bool, translation: CGFloat) -> Bool {
        offset(open: open, translation: translation) < -width / 2
    }
}

struct StockSwipeRow<Content: View, Actions: View>: View {
    let id: String
    let flow: InventoryFlowActions
    let hint: Bool
    let count: Int
    @ViewBuilder let content: () -> Content
    @ViewBuilder let actions: () -> Actions
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var shift: CGFloat?
    @State private var preview = false
    @State private var touched = false

    private var distance: StockSwipeDistance { .init(width: 76 * CGFloat(count)) }
    private var open: Bool { flow.openSwipe == id }
    var body: some View {
        let peek = preview && !reduced && !touched && flow.openSwipe == nil
        let x = peek ? -(distance.width * 0.6).rounded() : distance.offset(open: open, translation: shift ?? 0)
        content()
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, WebMetric.rowPadding)
            .background(ObiInk.page)
            .allowsHitTesting(!open)
            .overlay {
                if open { Color.clear.contentShape(Rectangle()).onTapGesture { flow.openSwipe = nil } }
            }
            .offset(x: x)
            .animation(reduced || shift != nil ? nil : LedgerMotion.swipe, value: x)
            .animation(reduced || touched ? nil : .easeInOut(duration: 0.49), value: preview)
            .background(alignment: .trailing) {
                HStack(spacing: 0, content: actions)
                    .allowsHitTesting(open).accessibilityHidden(!open)
            }
            .clipped()
            .contentShape(Rectangle())
            .gesture(StockPan { state, x in
                switch state {
                case .began, .changed:
                    touched = true
                    if !open { flow.openSwipe = nil }
                    shift = x
                case .ended:
                    flow.openSwipe = distance.settlesOpen(open: open, translation: x) ? id : nil
                    shift = nil
                default: shift = nil
                }
            })
            .accessibilityActions { if !open { actions() } }
            .onDisappear { if open { flow.openSwipe = nil } }
            .task(id: hint && !reduced) {
                let key = "obi-swipe-hint"
                guard hint, !reduced, !UserDefaults.standard.bool(forKey: key) else { return }
                defer { preview = false }
                do {
                    try await Task.sleep(for: .milliseconds(900))
                    guard !touched, flow.openSwipe == nil else { return }
                    UserDefaults.standard.set(true, forKey: key)
                    preview = true
                    try await Task.sleep(for: .milliseconds(910))
                } catch { return }
            }
    }

}

// 在识别前拒绝纵向拖动，让 List 原有的滚动与 NavigationLink 点按继续工作。
private struct StockPan: UIGestureRecognizerRepresentable {
    let handle: (UIGestureRecognizer.State, CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let delta = pan.translation(in: pan.view)
            return abs(delta.x) > abs(delta.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        handle(recognizer.state, recognizer.translation(in: recognizer.view).x)
    }
}

struct StockSwipeStyle: ButtonStyle {
    let primary: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.titleOnly)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(primary ? ObiInk.black : ObiInk.text)
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.65 : 1)
            .frame(width: 76).frame(maxHeight: .infinity)
            .background(primary ? ObiInk.yellow : ObiInk.surface3)
            .contentShape(Rectangle())
    }
}
