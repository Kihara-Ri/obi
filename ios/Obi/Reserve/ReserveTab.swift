// 「找专辑」顶部的两个分段：自己想要的，和客户委托的。
import Foundation

enum ReserveTab: String {
    case mine, orders
    var action: String { self == .mine ? "添加" : "新委托" }
    func label(count: Int) -> String {
        (self == .mine ? "想要" : "委托") + (count > 0 ? " \(count)" : "")
    }
}
