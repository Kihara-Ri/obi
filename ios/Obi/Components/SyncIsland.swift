// 灵动岛两侧的同步状态：左边转圈、右边几个字，做法同保存提示（应用自己的窗口，D-077），不依赖实时活动。
// 只在应用前台、竖屏的灵动岛机型上出现，不接任何触控；最长 limit 秒，之后由页面里的横条接手，免得一直盖住时钟。
import SwiftUI
import UIKit

@MainActor @Observable final class SyncIslandState {
    var text = ""
    var label = ""
    var visible = false
}

@MainActor @Observable final class SyncIsland {
    static let limit: TimeInterval = 8
    static let size = CGSize(width: 250, height: IslandMetric.height)

    private var window: ExpandedNoticeWindow?
    private var state: SyncIslandState?
    private var since = Date.distantPast

    var isShown: Bool { window != nil }
    var remaining: TimeInterval { max(0, Self.limit - Date.now.timeIntervalSince(since)) }

    /// 返回 false：这台设备没有岛、不在前台，或这一轮已经显示满时长。
    func show(text: String, label: String, reduced: Bool, scene: UIWindowScene? = nil) -> Bool {
        if let state {
            guard remaining > 0 else { return false }
            state.text = text
            state.label = label
            return true
        }
        guard let scene = scene ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let key = scene.keyWindow else { return false }
        let safeTop = key.safeAreaInsets.top
        guard scene.effectiveGeometry.interfaceOrientation.isPortrait, safeTop >= IslandMetric.inset else { return false }
        let state = SyncIslandState()
        state.text = text
        state.label = label
        let window = ExpandedNoticeWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.windowLevel = .statusBar + 1
        window.backgroundColor = .clear
        let host = ExpandedNoticeHost(rootView: SyncIslandContent(state: state, safeTop: safeTop, reduced: reduced))
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        window.rootViewController = host
        self.window = window
        self.state = state
        since = .now
        window.isHidden = false
        host.setNeedsStatusBarAppearanceUpdate()
        return true
    }

    func hide(immediate: Bool = false) {
        guard let window else { return }
        let old = state
        self.window = nil
        state = nil
        if immediate { window.isHidden = true; return }
        withAnimation(.easeInOut(duration: 0.22)) { old?.visible = false }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(240))
            window.isHidden = true
        }
    }
}

private struct SyncIslandContent: View {
    let state: SyncIslandState
    let safeTop: CGFloat
    let reduced: Bool
    @State private var turning = false

    var body: some View {
        let open = state.visible
        ZStack {
            Capsule().fill(.black)
                .frame(width: open || reduced ? SyncIsland.size.width : 94, height: SyncIsland.size.height)
            HStack {
                Image(systemName: "arrow.trianglehead.clockwise")
                    .foregroundStyle(ObiInk.yellow)
                    .rotationEffect(.degrees(turning ? 360 : 0))
                Spacer()
                Text(state.text).foregroundStyle(.white).monospacedDigit().lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.2), value: state.text)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16)
            .frame(width: SyncIsland.size.width)
            .opacity(open ? 1 : 0)
        }
        .opacity(open || !reduced ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.label)
        // 硬件岛顶边在安全区底边之上 48pt。
        .padding(.top, safeTop - 48)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .onAppear {
            withAnimation(reduced ? .easeOut(duration: 0.16) : .spring(response: 0.38, dampingFraction: 0.83)) {
                state.visible = true
            }
            if !reduced { withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { turning = true } }
        }
    }
}
