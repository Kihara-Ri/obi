// 顶部通知的文字拆分与导出面板的算价示例，例子与 web/tests/notice.test.mjs 相同。
import Foundation
import SwiftUI
import UIKit
@testable import Obi
import Testing

@Test func noticeSplitsActionAndObjectLikeWeb() {
    #expect(NoticeText.split("新增 · Atom Heart Mother") == ("新增", "Atom Heart Mother"))
    #expect(NoticeText.split("已调回海外") == ("已调回海外", ""))
    #expect(NoticeText.split("副本资料已变化，请重新打开清单核对。") == ("", "副本资料已变化，请重新打开清单核对。"))
    #expect(NoticeText.split("Upload complete") == ("", "Upload complete"))
    #expect(NoticeText.split("这是一个很长很长的动作 · X") == ("", "这是一个很长很长的动作 · X"))
    #expect(abs(NoticeText.width("ab新") - 2.1) < 0.0001)
}

@Test func priceExamplePicksMedianKnownCost() throws {
    let rows = try [#"{"id":"b","title":"B","cost":"183.2"}"#, #"{"id":"a","title":"A","cost":"100"}"#,
                    #"{"id":"c","title":"C","cost":null}"#].map(testRecord)
    let example = try #require(PriceExample(rows, rate: 15, fee: 10, profit: 50))
    #expect(example.title == "A" && example.own == 100 && example.labor == 25 && example.shown == 125)
    #expect(example.profit == 50 && example.price == 175)
    let more = try #require(PriceExample(rows + [testRecord(#"{"id":"d","title":"D","cost":"300"}"#)], rate: 15, fee: 10, profit: 50))
    #expect(more.title == "B" && more.shown == 221 && more.price == 271)
    #expect(PriceExample([try testRecord(#"{"id":"c","title":"C","cost":""}"#)], rate: 15, fee: 10, profit: 50) == nil)
}


/// 真实窗口里，即使底层页面忽略安全区，通知也必须从系统状态栏下缘开始。
@MainActor private final class NoticeFrames {
    var frames: [CGRect] = []
}

@MainActor @Test func noticeStartsBelowStatusBar() async throws {
    let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let previous = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    let probe = NoticeFrames()
    let view = Color.white.ignoresSafeArea().overlay(alignment: .top) {
        NoticeOverlay { island in
            IslandNotice(kind: .ok, text: "编辑专辑 · Sample Album",
                         action: .init(label: "撤销", run: {}), island: island)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { probe.frames.append($0) }
        }
    }
    let host = UIHostingController(rootView: view)
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer { window.isHidden = true; previous?.makeKeyAndVisible() }
    host.view.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(400))
    let frame = try #require(probe.frames.last)
    let safeTop = host.view.safeAreaInsets.top
    #expect(safeTop > 0)
    #expect(frame.minY >= safeTop, "Notification at \(frame.minY) overlaps system safe area \(safeTop)")
    #expect(frame.height >= 44)
}
