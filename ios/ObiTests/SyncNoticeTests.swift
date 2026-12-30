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

@MainActor @Test func syncNoticeStaysQuietForTheLocalLedger() {
    typealias Notice = SyncNotice.Content
    #expect(Notice(phase: .syncing, waiting: 1, review: 0, local: true) == nil)
    #expect(Notice(phase: .offline, waiting: 0, review: 0, local: true) == nil)
    #expect(Notice(phase: .idle, waiting: 0, review: 1, local: true)?.action == .review)
    #expect(Notice(phase: .failed(message: "空间不足"), waiting: 0, review: 0, local: true)?.title == "本机账本出错：空间不足")
    #expect(Notice(phase: .syncing, waiting: 0, review: 0, merging: 3)?.title == "正在并入本机账本 · 剩 3 项")
    #expect(Notice(phase: .offline, waiting: 0, review: 0, merging: 3)?.title == "离线 · 本机账本还有 3 项")
}

@MainActor @Test func onlyWorkInProgressGoesToTheIsland() {
    typealias Notice = SyncNotice.Content
    #expect(Notice(phase: .syncing, waiting: 2, review: 0)?.progress == "2 项")
    #expect(Notice(phase: .syncing, waiting: 0, review: 0)?.progress == "同步中")
    #expect(Notice(phase: .syncing, waiting: 0, review: 0, merging: 3)?.progress == "剩 3")
    #expect(Notice(phase: .offline, waiting: 1, review: 0)?.progress == nil)
    #expect(Notice(phase: .offline, waiting: 0, review: 0, merging: 3)?.progress == nil)
    #expect(Notice(phase: .needsLogin, waiting: 1, review: 0)?.progress == nil)
    #expect(Notice(phase: .syncing, waiting: 0, review: 1)?.progress == nil)
}
