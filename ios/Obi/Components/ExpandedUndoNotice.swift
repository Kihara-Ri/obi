// 短时撤销通知：应用自己的独立窗口覆盖状态栏，但不改变主窗口安全区，不依赖系统是否呈现实时活动。
import SwiftUI
import UIKit

enum OperationNoticeStatus: String {
    case saved, recorded, attention
    var title: String {
        switch self { case .saved: "已保存"; case .recorded: "已记录"; case .attention: "待处理" }
    }
    var icon: String { self == .attention ? "exclamationmark.circle.fill" : "checkmark.circle.fill" }
    var color: Color { self == .attention ? .orange : .green }
    var kind: IslandNotice.Kind { self == .attention ? .warn : .ok }
}

struct ExpandedNoticeLayout {
    static let top: CGFloat = 6
    static let gutter: CGFloat = 11
    static let corner: CGFloat = 37
    static func frame(width: CGFloat, safeTop: CGFloat) -> CGRect {
        CGRect(x: gutter, y: top, width: max(0, width - gutter * 2),
               height: max(94, safeTop + 44))
    }
}

@MainActor final class ExpandedNoticeWindow: UIWindow {
    var touchArea = CGRect.zero
    override var canBecomeKey: Bool { false }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        UIBezierPath(roundedRect: touchArea, cornerRadius: ExpandedNoticeLayout.corner).contains(point)
    }
}

@MainActor final class ExpandedNoticeHost<Content: View>: UIHostingController<Content> {
    override var prefersStatusBarHidden: Bool { true }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
}

@MainActor @Observable final class ExpandedNoticeMotion {
    var visible = false
    var busy = false
}

@MainActor @Observable final class ExpandedUndoNotice {
    private var window: ExpandedNoticeWindow?
    private var motion: ExpandedNoticeMotion?
    private var displayedID: UUID?
    private var displayedStatus: OperationNoticeStatus?

    func show(id: UUID, text: String, until: Date?, reduced: Bool, scene: UIWindowScene? = nil,
              status: OperationNoticeStatus = .saved,
              art: [ArtworkReference] = [], loader: CoverLoader? = nil, undo: (@MainActor () -> Void)?, dismiss: @escaping @MainActor () -> Void) -> Bool {
        if displayedID == id, displayedStatus == status, window != nil { return true }
        hide(immediate: true)
        guard let scene = scene ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let key = scene.keyWindow else { return false }
        let safeTop = key.safeAreaInsets.top
        guard scene.effectiveGeometry.interfaceOrientation.isPortrait, safeTop >= IslandMetric.inset else { return false }
        let frame = ExpandedNoticeLayout.frame(width: scene.effectiveGeometry.coordinateSpace.bounds.width, safeTop: safeTop)
        let window = ExpandedNoticeWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.windowLevel = .statusBar + 1
        window.backgroundColor = .clear
        window.touchArea = frame
        let motion = ExpandedNoticeMotion()
        let host = ExpandedNoticeHost(rootView: ExpandedUndoContent(
            text: text, until: until, layout: frame, safeTop: safeTop, motion: motion,
            reduced: reduced, status: status, art: art, loader: loader, undo: undo, dismiss: dismiss
        ))
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        window.rootViewController = host
        self.window = window
        self.motion = motion
        displayedID = id
        displayedStatus = status
        window.isHidden = false
        host.setNeedsStatusBarAppearanceUpdate()
        return true
    }

    func hide(immediate: Bool = false) {
        guard let window else { return }
        displayedID = nil
        displayedStatus = nil
        self.window = nil
        if immediate { window.isHidden = true; motion = nil; return }
        let old = motion
        self.motion = nil
        window.isUserInteractionEnabled = false
        withAnimation(.easeInOut(duration: 0.22)) { old?.visible = false }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(240))
            window.isHidden = true
        }
    }
}
