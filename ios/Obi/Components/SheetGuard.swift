// 有未保存改动的面板往下拉时，像点取消一样立刻询问是否放弃，不只是弹回。对照 web/src/components/ui/Drawer.tsx 的 onClose。
// 用法：.sheetGuard(有改动或正在保存, ask: 弹出确认)。正在保存时 ask 传空，只挡住不询问。
import SwiftUI
import UIKit

extension View {
    func sheetGuard(_ blocked: Bool, ask: (() -> Void)?) -> some View {
        interactiveDismissDisabled(blocked)
            .background { SheetAttemptReader(ask: blocked ? ask : nil).accessibilityHidden(true) }
    }
}

/// SwiftUI 只能禁止下拉收起，不告诉我们用户拉过。这里在系统回调前接一层，其余回调原样交还给 SwiftUI。
private struct SheetAttemptReader: UIViewRepresentable {
    let ask: (() -> Void)?

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Probe, context: Context) {
        view.ask = ask
        view.attach()
    }

    final class Probe: UIView {
        var ask: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attach()
        }

        func attach() {
            guard window != nil, let sheet = presentation else { return }
            if let relay = sheet.delegate as? SheetRelay {
                relay.probe = self
                return
            }
            let relay = SheetRelay(original: sheet.delegate)
            relay.probe = self
            // 系统只弱引用 delegate，跟着这次弹出一起释放。
            objc_setAssociatedObject(sheet, &SheetRelay.key, relay, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            sheet.delegate = relay
        }

        private var presentation: UIPresentationController? {
            var next: UIResponder? = self
            while let current = next, !(current is UIViewController) { next = current.next }
            guard var controller = next as? UIViewController else { return nil }
            while let parent = controller.parent { controller = parent }
            return controller.presentingViewController == nil ? nil : controller.presentationController
        }
    }
}

private final class SheetRelay: NSObject, UIAdaptivePresentationControllerDelegate {
    static var key: UInt8 = 0
    weak var probe: SheetAttemptReader.Probe?
    // 只在主线程的系统回调里读取。
    nonisolated(unsafe) private weak var original: (any UIAdaptivePresentationControllerDelegate)?

    init(original: (any UIAdaptivePresentationControllerDelegate)?) { self.original = original }

    func presentationControllerDidAttemptToDismiss(_ controller: UIPresentationController) {
        original?.presentationControllerDidAttemptToDismiss?(controller)
        probe?.ask?()
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || original?.responds(to: selector) == true
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? { original }
}
