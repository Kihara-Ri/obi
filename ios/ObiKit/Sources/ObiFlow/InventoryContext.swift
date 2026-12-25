// 批量操作只依赖模块、包裹和委托设置，其他同步字段变化不应影响库存筛选。
import ObiCore

public struct InventoryContext: Equatable, Sendable {
    public let modules: JSONValue?
    public let shipments: [JSONValue]
    public let settings: JSONValue

    public init(modules: JSONValue?, shipments: [JSONValue], settings: JSONValue) {
        self.modules = modules
        self.shipments = shipments
        self.settings = settings
    }

    public init(_ snapshot: LedgerSnapshot) {
        self.init(modules: snapshot.modules, shipments: snapshot.shipments, settings: snapshot.settings)
    }
}
