// 验证真实 SwiftUI 布局：底栏首帧及稳定帧必须在同一距离，不等异步安全区状态回填。
import SwiftUI
import Testing
import UIKit
@testable import Obi

@MainActor private final class DockFrameProbe {
    var frames: [CGRect] = []
}

@MainActor @Test func dockStartsAtFinalBottomGap() async throws {
    let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let previous = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    let probe = DockFrameProbe()
    let view = Color.clear.ledgerDock {
        Color.red.frame(height: 58)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { probe.frames.append($0) }
    }
    let host = UIHostingController(rootView: view)
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer { window.isHidden = true; previous?.makeKeyAndVisible() }
    host.view.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(500))
    let bottom = host.view.safeAreaInsets.bottom
    let gap = bottom > 0 ? max(14, bottom - 14) : 8
    let height = window.bounds.height
    let valid = probe.frames.filter { $0.height > 50 && $0.maxY > height / 2 }
    #expect(!valid.isEmpty)
    for frame in valid {
        #expect(abs(height - frame.maxY - gap) < 1, "First and subsequent dock positions must match: \(valid), safe area: \(bottom)")
    }
}

@Test func dockGapMatchesAllSafeAreas() {
    for (inset, gap): (CGFloat, CGFloat) in [(34, 20), (21, 14), (0, 8)] {
        #expect(inset - LedgerDockGeometry.drop(bottom: inset) == gap)
    }
    #expect(LedgerDockGeometry.drop(bottom: 300) == 0)
}
