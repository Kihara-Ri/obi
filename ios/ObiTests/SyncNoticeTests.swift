// 顶部同步提示：该说什么、哪些要用户动手、哪些只是短暂状态。
import ObiSync
import Testing
@testable import Obi

@MainActor @Test func syncNoticePutsActionableStatesFirst() {
    typealias Notice = SyncNotice.Content
    #expect(Notice(phase: .idle, waiting: 0, review: 0) == nil)
    let sending = Notice(phase: .syncing, waiting: 1, review: 0)
    #expect(sending?.title == "正在同步 · 1 项待发送")
    #expect(sending?.brief == true && sending?.action == nil)
    #expect(Notice(phase: .offline, waiting: 2, review: 0)?.title == "离线 · 2 项待发送")
    #expect(Notice(phase: .offline, waiting: 2, review: 1)?.action == .review)
    #expect(Notice(phase: .needsLogin, waiting: 0, review: 3)?.action == .login)
    #expect(Notice(phase: .failed(message: "超时"), waiting: 0, review: 0)?.action == .retry)
}
