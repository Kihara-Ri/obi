import Foundation
import ObiCore
@testable import ObiLocal
import Testing

/// 本机账本的金额规则与 domain_reservation_money.py 一致：只改发来的键，空白去掉，定金不超过价格。
@Test func localReserveMoneyRules() throws {
    var item: LocalRow = ["status": .string("found"), "deposit": .string("20.00")]
    try ReservationRules.setMoney(&item, ["price": .string("120"), "postage": .string("12.5")])
    #expect(item.text("price") == "120.00" && item.text("postage") == "12.50" && item.text("deposit") == "20.00")
    try ReservationRules.setMoney(&item, ["postage": .string("")])
    #expect(!item.has("postage") && item.has("price"))
    #expect(throws: (any Error).self) { try ReservationRules.setMoney(&item, ["price": .string("10")]) }
    var done: LocalRow = ["status": .string("delivered")]
    try ReservationRules.setMoney(&done, ["price": .string("9")])
    #expect(!done.has("price"))
}
