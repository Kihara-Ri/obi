// 「想要」（自己想找的）和「委托」（客户托找的）：两个独立页面，各自从「更多」进入。
import Foundation

enum ReserveTab {
    case mine, orders
    var title: String { self == .mine ? "想要" : "委托" }
    var action: String { self == .mine ? "添加" : "新委托" }
}
