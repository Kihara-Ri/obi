// 高级设置的权限边界、连接排序与灯箱反转。
import Foundation
import Testing
@testable import Obi

@MainActor @Test func advancedSettingsPermissionsAndActivity() throws {
    let state = try JSONDecoder().decode(MCPAccess.self, from: Data("""
    {"available":true,"permissions":[{"id":"inventory:read","label":"库存","write":false,"effect":"查库存"}],
    "bundles":[{"id":"view","label":"仅查看","summary":"查库存","scopes":["inventory:read"]}],
    "clients":[{"name":"other","scopes":["reserve:read"],"lastUsed":1760000000},{"name":"test","scopes":["inventory:read"],"lastUsed":1770000000}]}
    """.utf8))
    #expect(state.allowed == ["inventory:read"])
    #expect(state.level(["inventory:read"]) == "仅查看")
    #expect(state.level(["inventory:read","sale:write"]) == "自定义权限")
    #expect(state.level(["app:ledger"]) == "完整使用账本")
    #expect(state.connections().map(\.id) == ["client:test", "client:other"])
    #expect(MCPAccess.ago(60, now: 120) == "1 分钟前")
    #expect(AdvancedSettings.issues("dev&x=y").query?.contains("&x=") == false)
}

@MainActor @Test func operationActivityDecodesReviewAndReceipt() throws {
    let page = try JSONDecoder().decode(OperationActivity.Page.self, from: Data("""
    {"next":null,"incomplete":false,"pending":[{"id":"r","title":"保存文案","actor":"A","summary":"标题","expiresAt":1800}],
     "items":[{"id":"e","title":"保存文案","at":1200,"actor":"A","source":"MCP","outcome":"已提交",
               "ms":33,"detail":"已回读核验","operation":"save_listing_copy"}]}
    """.utf8))
    #expect(page.pending.first?.summary == "标题")
    #expect(page.items.first?.outcome == "已提交")
    #expect(page.next == nil)
}

@MainActor @Test func flipReversesAtEdge() {
    for angle in [0.0, 45, 89.9, 90, 137, 180, 98, 88, 0] {
        let front = FlipVisibility(angle: angle, rear: false)
        let rear = FlipVisibility(angle: angle, rear: true)
        #expect(front.visible != rear.visible)
        #expect(front.visible == (angle < 90))
    }
}
