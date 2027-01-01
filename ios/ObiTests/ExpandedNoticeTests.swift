import Foundation
import ObiCore
import ObiFlow
import ObiSync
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
    let shown = presenter.show(id: id, text: "编辑专辑　Sample Album", until: .now.addingTimeInterval(8),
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

// 按真实标记上架请求取出对应副本封面，而不是误用两枚勾选图标。
@Test func listingNoticeResolvesExactCover() throws {
    let cover = "/api/cover/0123456789abcdef.jpg"
    let source = #"{"epoch":"test","cursor":"test:1","version":1,"reset":true,"put":{"records":[{"id":"a","title":"Sample Album","status":"domestic","revision":1,"cover":"/api/cover/0123456789abcdef.jpg"},{"id":"b","title":"Other Album","status":"domestic","revision":1,"cover":"/api/cover/fedcba9876543210.jpg"}],"sales":[],"shipments":[]},"drop":{"records":[],"sales":[],"shipments":[]},"settings":{},"modules":{},"audit":[],"service":{}}"#
    var snapshot = LedgerSnapshot()
    try snapshot.apply(SyncChanges(data: Data(source.utf8)))
    let record = try #require(snapshot.records.first.map(Record.init))
    let request = try FlowPayload.markListed(records: [record], channel: "闲鱼")
    let notice = LedgerWriteNotice(summary: request.summary, path: request.path, body: request.body)
    #expect(notice.refs == ["a"])
    #expect(NoticeArt.find(notice.refs, in: snapshot) == [.cover(cover)])
}
