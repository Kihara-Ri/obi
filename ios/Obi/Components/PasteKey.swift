// 系统粘贴按钮。用户点按即授权，不再弹「允许粘贴」。用 UIPasteControl 是因为 SwiftUI 的 PasteButton 不能改成浅底深字。
import SwiftUI
import UniformTypeIdentifiers

struct PasteKey: View {
    let paste: @MainActor (String) -> Void
    @Environment(\.colorScheme) private var scheme

    // 系统按钮只在创建时取色，切换深浅色时重建。
    var body: some View { PasteControl(paste: paste).id(scheme) }
}

private struct PasteControl: UIViewRepresentable {
    let paste: @MainActor (String) -> Void

    func makeUIView(context: Context) -> UIPasteControl {
        let traits = UITraitCollection(userInterfaceStyle: context.environment.colorScheme == .dark ? .dark : .light)
        let style = UIPasteControl.Configuration()
        style.displayMode = .iconAndLabel
        style.cornerStyle = .capsule
        style.baseForegroundColor = UIColor(ObiInk.text).resolvedColor(with: traits)
        style.baseBackgroundColor = UIColor(ObiInk.surface3).resolvedColor(with: traits)
        let control = UIPasteControl(configuration: style)
        control.target = context.coordinator
        control.setContentHuggingPriority(.required, for: .horizontal)
        return control
    }

    func updateUIView(_ view: UIPasteControl, context: Context) { context.coordinator.receive = paste }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIPasteControl, context: Context) -> CGSize? {
        CGSize(width: 92, height: 34)
    }

    func makeCoordinator() -> Receiver { Receiver() }

    final class Receiver: UIResponder {
        var receive: (@MainActor (String) -> Void)?

        override init() {
            super.init()
            pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: [UTType.plainText.identifier])
        }

        override func paste(itemProviders: [NSItemProvider]) {
            guard let item = itemProviders.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return }
            item.loadObject(ofClass: NSString.self) { [weak self] value, _ in
                guard let text = value as? String else { return }
                Task { @MainActor in self?.receive?(text) }
            }
        }
    }
}
