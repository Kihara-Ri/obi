// 以 AppNav.tsx 的 2.3fr 列宽和 playTab 的关键帧作为回归基准。
import Foundation
import Testing
@testable import Obi

@Test func navPillStaysOnWeightedTrack() {
    for width: CGFloat in [320, 378, 520] {
        for count in 2...4 {
            for selected in 0..<count {
                let g = DockGeometry(width: width, count: count, selected: selected)
                let unit = (width - 14) / (CGFloat(count) + 1.3)
                #expect(abs(g.start(selected) - CGFloat(selected) * unit) < 0.001)
                #expect(abs(g.width(selected) - unit * 2.3) < 0.001)
                for i in 0..<count {
                    let right = i + 1 == count ? width - 14 : g.start(i + 1)
                    #expect(abs(g.start(i) + g.width(i) - right) < 0.001)
                }
            }
        }
    }
}

@Test func tabDepthMatchesWebAtKeyframes() {
    let flat = PagePose(x: 0, scale: 1, opacity: 1)
    #expect(PagePose.sample(entering: true, progress: 0) == PagePose(x: 0.26, scale: 0.88, opacity: 0))
    #expect(PagePose.sample(entering: true, progress: 0.45) == PagePose(x: 0.08, scale: 0.94, opacity: 1))
    #expect(PagePose.sample(entering: true, progress: 1) == flat)
    #expect(PagePose.sample(entering: false, progress: 0) == flat)
    #expect(PagePose.sample(entering: false, progress: 0.7) == PagePose(x: 0.16, scale: 0.88, opacity: 0.55))
    #expect(PagePose.sample(entering: false, progress: 1) == PagePose(x: 0.22, scale: 0.86, opacity: 0))
}

@Test func landscapeScrollUsesWebThresholds() {
    var state = DockScroll()
    state.observe(79)
    #expect(!state.tucked)
    state.observe(90)
    #expect(state.tucked)
    state.observe(84)
    #expect(state.tucked)
    state.observe(82)
    #expect(!state.tucked)
    state.observe(95)
    state.observe(78)
    #expect(!state.tucked)
}

@Test func retargetingDropsStaleLayersAndUsesSlotDirection() {
    let pages: [LedgerPage] = [.stock, .transit, .trade, .more]
    var from = LedgerPage.stock
    for target in [LedgerPage.more, .stock, .more, .transit, .trade, .stock] {
        let layers = pages.map { LedgerLayer(page: $0, from: from, to: target) }
        #expect(layers.filter(\.visible).count == 2)
        #expect(layers.filter(\.active).count == 1)
        #expect(layers[from.rawValue].visible && layers[target.rawValue].active)
        #expect(layers[target.rawValue].side == (target.rawValue > from.rawValue ? 1 : -1))
        from = target
    }
}

@Test func dockCanReverseBeforeBodyHasAppeared() {
    var pages = PageHandoff()
    let now = ContinuousClock.now
    pages.request(.more, now: now, reduced: false)
    pages.request(.stock, now: now.advanced(by: .milliseconds(90)), reduced: false)
    #expect(pages.current == .stock)
    let next = now.advanced(by: .seconds(1))
    pages.request(.more, now: next, reduced: false)
    pages.request(.transit, now: next.advanced(by: .milliseconds(100)), reduced: false)
    #expect(pages.current == .more && pages.previous == .stock)
    pages.request(.trade, now: next.advanced(by: .milliseconds(210)), reduced: false)
    #expect(pages.current == .trade)
    pages.request(.stock, now: next.advanced(by: .milliseconds(220)), reduced: true)
    #expect(pages.current == .stock)
}

@Test func pageLayersNeverBothDisappear() {
    for reduced in [false, true] {
        for time in stride(from: 0.0, through: 590.0, by: 5) {
            let incoming = PagePose.at(time, entering: true, header: false, reduced: reduced)
            let outgoing = PagePose.at(time, entering: false, header: false, reduced: reduced)
            #expect(max(incoming.opacity, outgoing.opacity) >= 0.49)
            if reduced {
                #expect(incoming.scale == 1 && outgoing.scale == 1 && incoming.x == 0 && outgoing.x == 0)
            }
        }
    }
}

@MainActor @Test func pageClockWaitsForLayoutAndKeepsSharedOrigin() {
    let playback = PagePlayback()
    let firstFrame = Date(timeIntervalSince1970: 5)
    #expect(playback.elapsed(at: firstFrame) == 0)
    playback.begin(at: firstFrame)
    playback.begin(at: firstFrame.addingTimeInterval(0.1))
    #expect(playback.elapsed(at: firstFrame.addingTimeInterval(-0.05)) == 0)
    #expect(abs(playback.elapsed(at: firstFrame.addingTimeInterval(0.2)) - 200) < 0.01)
    #expect(playback != PagePlayback())
}
