// 授权过期时的小面板。用 UIKit 从最上层页面弹出，正在录入的面板不会被关掉，输入也保留。
import SwiftUI

@MainActor
enum ReauthorizeSheet {
    static func present(_ flow: SignInFlow) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard var top = scene?.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        guard !(top is Host) else { return }
        let host = Host(rootView: ReauthorizePanel(flow: flow))
        host.view.backgroundColor = UIColor(ObiInk.panel)
        host.overrideUserInterfaceStyle = top.traitCollection.userInterfaceStyle
        host.sheetPresentationController?.detents = [.custom { _ in 240 }]
        host.sheetPresentationController?.prefersGrabberVisible = true
        host.rootView.close = { [weak host] in host?.dismiss(animated: true) }
        top.present(host, animated: true)
    }

    private final class Host: UIHostingController<ReauthorizePanel> {}
}

struct ReauthorizePanel: View {
    let flow: SignInFlow
    var close: () -> Void = {}

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Button("稍后", action: close).buttonStyle(ObiActionStyle(primary: false, quiet: true)).disabled(flow.busy)
                Spacer()
            }
            .overlay { Text("重新登录").obiType(.page, .semibold).foregroundStyle(ObiInk.text).accessibilityAddTraits(.isHeader) }
            SignInCodeStep(flow: flow).frame(maxWidth: 300).padding(.horizontal, 24)
            Spacer(minLength: 0)
        }
        .padding(.top, 16).padding(.horizontal, 12)
        .ledgerAnimation(value: flow.problem)
        .interactiveDismissDisabled(flow.busy)
        .onChange(of: flow.finished) { if flow.finished { close() } }
    }
}
