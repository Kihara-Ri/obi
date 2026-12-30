import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Obi

@Test func expandedNoticeFitsHardwareAreaAcrossPhoneWidths() {
    for width: CGFloat in [320, 375, 390, 402, 430] {
        for safeTop: CGFloat in [59, 62] {
            let frame = ExpandedNoticeLayout.frame(width: width, safeTop: safeTop)
            #expect(frame.minX == 11)
            #expect(frame.maxX == width - 11)
            #expect(frame.minY < safeTop)
            #expect(frame.maxY > safeTop + 40)
            #expect(frame.height >= 94)
        }
    }
}

@MainActor @Test func expandedNoticeWindowDoesNotStealFocusOrBlockPage() async throws {
    let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let key = try #require(scene.keyWindow)
    let safeTop = key.safeAreaInsets.top
    guard safeTop >= IslandMetric.inset else { return }
    let presenter = ExpandedUndoNotice()
    let id = UUID()
    defer { presenter.hide(immediate: true) }
    let shown = presenter.show(id: id, text: "编辑专辑 · Sample Album", until: .now.addingTimeInterval(8),
        reduced: true, scene: scene, undo: {}, dismiss: {})
    #expect(shown)
    try await Task.sleep(for: .milliseconds(300))
    let overlay = try #require(scene.windows.first { $0.windowLevel == .statusBar + 1 && !$0.isHidden })
    #expect(scene.keyWindow === key)
    #expect(overlay.point(inside: CGPoint(x: overlay.bounds.midX, y: 75), with: nil))
    #expect(!overlay.point(inside: CGPoint(x: overlay.bounds.midX, y: 250), with: nil))
    #expect(overlay.hitTest(CGPoint(x: overlay.bounds.width - 63, y: 82), with: nil) != nil)
    #expect(overlay.hitTest(CGPoint(x: overlay.bounds.midX, y: 250), with: nil) == nil)
    presenter.hide(immediate: true)
    #expect(overlay.isHidden)
    #expect(scene.keyWindow === key)
    #expect(overlay.rootViewController?.prefersStatusBarHidden == true)
}
