// 系统入口拒绝非白名单跳转和附带参数。应用锁覆盖前后台，分享内容只在专用组中保存。
import Foundation
@testable import Obi
import Testing

@Test func strictShortcutURLs() throws {
    for action in QuickAction.allCases {
        let url = try #require(URL(string: "obi://quick/" + action.rawValue))
        #expect(QuickAction.parse(url, scheme: "obi") == action)
    }
    for raw in ["obi://quick/scan?token=1", "obi://quick/add#x", "obi://quick/delete", "obi://oauth", "other://quick/add"] {
        #expect(QuickAction.parse(try #require(URL(string: raw)), scheme: "obi") == nil)
    }
}

@MainActor @Test func lockedBeforeFirstFrameAndAfterBackground() {
    let gate = DeviceGate(enabled: true)
    #expect(gate.locked && !gate.active)
    gate.deactivate(background: true)
    #expect(gate.locked)
    let unlocked = DeviceGate(enabled: false)
    unlocked.deactivate(background: true)
    #expect(!unlocked.locked)
}

@Test func inboxValidationAndKeychainRoundTrip() throws {
    #expect(InboxItem("   ") == nil)
    #expect(InboxItem(String(repeating: "字", count: 700)) == nil)
    let item = try #require(InboxItem("  " + UUID().uuidString + "  "))
    try item.save()
    defer { try? item.delete() }
    try item.save()
    #expect(try InboxItem.read().filter { $0.id == item.id } == [item])
    try item.delete()
    #expect(try !InboxItem.read().contains(item))
}
