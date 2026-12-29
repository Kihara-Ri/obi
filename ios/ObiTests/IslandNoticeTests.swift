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


/// 在真正的手机窗口渲染合成详情页，确认通知不会挡住系统状态栏、导航或封面。
@MainActor private final class NoticeFrames {
    var frames: [CGRect] = []
    var back = CGRect.zero
    var more = CGRect.zero
    var art = CGRect.zero
}

@MainActor private struct NoticeFixture: View {
    var text: String
    var action: Bool
    var reduced: Bool
    let probe: NoticeFrames
    @State var show = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button("返回") {}.frame(width: 44, height: 44)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { probe.back = $0 }
                Spacer()
                Text("专辑详情").obiType(.page, .semibold)
                Spacer()
                Button("更多") {}.frame(width: 44, height: 44)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { probe.more = $0 }
            }
            .frame(height: 52).padding(.horizontal, 16)
            HStack {
                RoundedRectangle(cornerRadius: 9).fill(ObiInk.yellow).frame(width: 86, height: 86)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { probe.art = $0 }
                Text("示例专辑").obiType(.page, .semibold)
                Spacer()
            }.padding(.horizontal, 16)
            Spacer()
        }
        .background(ObiInk.page.ignoresSafeArea())
        .overlay(alignment: .top) {
            NoticeOverlay { island in
                if show {
                    IslandNotice(kind: action ? .ok : .warn, text: text,
                                 action: action ? .init(label: "撤销", run: {}) : nil,
                                 until: action ? Date.now.addingTimeInterval(8) : nil, island: island)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { probe.frames.append($0) }
                        .transition(.notice(island: island, reduced: reduced))
                }
            }
            .animation(reduced ? .easeOut(duration: 0.2) : .notice, value: show)
        }
        .task { show = true }
    }
}

@MainActor @Test func noticeStartsBelowStatusBar() async throws {
    let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let previous = scene.windows.first(where: \.isKeyWindow)
    for (idx, fixture) in [
        ("编辑专辑 · Sample Album with a deliberately very long title", true, false, ColorScheme.dark),
        ("新增 · Sample Album", true, true, ColorScheme.light),
        ("副本资料已变化，请重新打开清单核对。", false, false, ColorScheme.dark),
        ("已同步", false, true, ColorScheme.light),
    ].enumerated() {
        let window = UIWindow(windowScene: scene)
        let probe = NoticeFrames()
        let view = NoticeFixture(text: fixture.0, action: fixture.1, reduced: fixture.2, probe: probe)
            .preferredColorScheme(fixture.3)
        let host = UIHostingController(rootView: view)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(600))
        let frame = try #require(probe.frames.last)
        let safeTop = host.view.safeAreaInsets.top
        #expect(safeTop > 0)
        #expect(frame.minY >= safeTop, "Notification at \(frame.minY) overlaps system safe area \(safeTop)")
        if safeTop >= IslandMetric.inset {
            #expect(abs(frame.height - 44) < 1)
            #expect(frame.width <= 224.1)
            #expect(frame.minX >= probe.back.maxX && frame.maxX <= probe.more.minX)
            #expect(frame.maxY <= probe.art.minY)
            for measured in probe.frames {
                #expect(measured.minY >= safeTop && measured.maxY <= probe.art.minY)
            }
        }
        // 只保存合成验收页面截图，可由模拟器容器取出做视觉核验。
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        if let png = image.pngData() {
            try png.write(to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("notice-compact-\(idx).png"))
        }
    }
    #expect(IslandMetric.availableWidth(320) == 176)
    #expect(IslandMetric.availableWidth(390) == 224)
}
