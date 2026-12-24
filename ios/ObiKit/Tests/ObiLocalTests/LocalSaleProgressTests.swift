// 合并发货会改到别的销售单，合并到服务器时也要认出两边都改过的单和换了编号的客户。
import Foundation
import ObiCore
import Testing
@testable import ObiLocal

@Test func combinedShippingTouchesEverySale() throws {
    let ship = try JSONValue(data: Data(#"{"action":"ship","ids":["a","b"],"date":"2026-12-08"}"#.utf8))
    #expect(LocalBase.touched(path: "/api/sale-action", body: ship) == ["sale:a", "sale:b"])
    let sell = try JSONValue(data: Data(#"{"ids":["record"],"shipWith":["a"]}"#.utf8))
    #expect(LocalBase.touched(path: "/api/sales", body: sell) == ["sale:a"])
    let terms = try JSONValue(data: Data(#"{"action":"terms","id":"a","buyer":"local"}"#.utf8))
    #expect(LocalBase.touched(path: "/api/sale-action", body: terms) == ["sale:a"])
}

@Test func buyerFollowsTheServerCustomer() throws {
    let body = Data(#"{"action":"terms","id":"a","buyer":"local"}"#.utf8)
    let sent = try LocalRebase.rewrite(body, path: "/api/sale-action", settings: .object([]), aliases: ["local": "server"])
    #expect(try JSONValue(data: sent)["buyer"] == .string("server"))
}
