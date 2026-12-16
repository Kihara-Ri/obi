// 高级设置的权限边界、连接排序与灯箱反转。
import Foundation
import Testing
@testable import Obi

@MainActor @Test func advancedSettingsPermissionsAndActivity() throws {
    let state = try JSONDecoder().decode(MCPAccess.self, from: Data("""
    {"available":true,"scopes":["reserve:read","app:ledger","unknown","collection:list","reserve:repair","catalog:read","reserve:add","reserve:edit"],
     "bundles":[{"id":"read","label":"读","scopes":["reserve:read"]},{"id":"blocked","label":"其他","scopes":["app:ledger"]}],
    "clients":[{"name":"other","scopes":["reserve:read"],"lastUsed":1760000000},{"name":"test","scopes":["collection:list"],"createdAt":"2025-01-01T00:00:00Z","lastUsed":1770000000}]}
    """.utf8))
    #expect(MCPAccess.labels["edition:write"] == "核对实物版本")
    #expect(MCPAccess.order.suffix(7) == ["edition:write", "copy:write", "ledger:read", "purchase:write", "shipment:write", "sale:write", "customer:write"])
    #expect(state.presets.map(\.id) == ["read"])
    #expect(state.allowed == ["collection:list", "reserve:read", "catalog:read", "reserve:add", "reserve:edit", "reserve:repair"])
    #expect(state.allowed.compactMap { MCPAccess.labels[$0] }.suffix(4) == ["查公开目录", "添加委托专辑", "提交委托修改建议", "修复委托资料"])
    #expect(state.connections().map(\.id) == ["client:test", "client:other"])
    #expect(MCPAccess.ago(60, now: 120) == "1 分钟前")
    #expect(AdvancedSettings.issues("dev&x=y").query?.contains("&x=") == false)
}

@MainActor @Test func flipReversesAtEdge() {
    for angle in [0.0, 45, 89.9, 90, 137, 180, 98, 88, 0] {
        let front = FlipVisibility(angle: angle, rear: false)
        let rear = FlipVisibility(angle: angle, rear: true)
        #expect(front.visible != rear.visible)
        #expect(front.visible == (angle < 90))
    }
}
