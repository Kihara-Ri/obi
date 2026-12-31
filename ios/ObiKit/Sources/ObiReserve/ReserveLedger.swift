// 从账本设置读取想要和委托，对照 web/src/core/reservations.ts。
import Foundation
import ObiCore

public enum ReserveStatus: String, Sendable {
    case wanted, found, delivered
}

public struct ReserveItem: Equatable, Identifiable, Sendable {
    public let id: String
    public let status: ReserveStatus
    public let title: String
    public let artist: String
    public let requirement: String
    public let note: String
    public let deposit: Money?
    /// 只有定金占一部分时才填，留空按全款。
    public let price: Money?
    /// 寄出运费、包装费的预估。
    public let postage: Money?
    public let packing: Money?
    public let recordID: String?
    public let saleID: String?
    public let lastRecordID: String?
    public let cover: String?
    public let year: String?
    public let via: String?
    public let albumID: String?
    public let source: String?

    public init?(_ raw: JSONValue) {
        guard let id = raw["id"]?.stringValue, !id.isEmpty,
              let status = raw["status"]?.stringValue.flatMap(ReserveStatus.init) else { return nil }
        self.id = id
        self.status = status
        title = raw.text("title")
        artist = raw.text("artist")
        requirement = raw.text("requirement")
        note = raw.text("note")
        deposit = Money(json: raw["deposit"])
        price = Money(json: raw["price"])
        postage = Money(json: raw["postage"])
        packing = Money(json: raw["packing"])
        recordID = raw["recordId"]?.stringValue
        saleID = raw["saleId"]?.stringValue
        lastRecordID = raw["lastRecordId"]?.stringValue
        cover = raw["cover"]?.stringValue
        year = raw["year"]?.stringValue
        via = raw["via"]?.stringValue
        albumID = raw["albumId"]?.stringValue
        source = raw["source"]?.stringValue
    }

    public var isUnlinked: Bool { status == .wanted || (status == .found && recordID == nil) }
    public var isLocked: Bool { status == .delivered }
    public var canDelete: Bool { status == .wanted }
    public var canUnlink: Bool { status == .found }
    public var canMarkFound: Bool { status == .wanted }
    public var canEditCredits: Bool { !isLocked && recordID == nil }
    public var label: String { [title, artist].filter { !$0.isEmpty }.joined(separator: " — ") }
}

public struct ReserveOrder: Equatable, Identifiable, Sendable {
    public let id: String
    public let createdAt: String
    public let due: String
    public let note: String
    public let legacyDeposit: Money?
    public let depositSaleID: String?
    public let items: [ReserveItem]

    public init?(_ raw: JSONValue) {
        guard let id = raw["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        createdAt = raw.text("createdAt")
        due = raw.text("due")
        note = raw.text("note")
        legacyDeposit = Money(json: raw["deposit"])
        depositSaleID = raw["depositSaleId"]?.stringValue
        items = raw["items"]?.arrayValues?.compactMap(ReserveItem.init) ?? []
    }

    public var isOpen: Bool { items.isEmpty || items.contains { !$0.isLocked } }
    public var canDelete: Bool { depositSaleID == nil && !items.contains(where: \.isLocked) }
    public var showsLegacy: Bool { depositSaleID != nil || (legacyDeposit?.decimal ?? 0) > 0 }
    public var found: Int { items.count { $0.status == .found } }
    public var delivered: Int { items.count(where: \.isLocked) }
}

public struct ReservePerson: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let note: String
    public let createdAt: String
    public let orders: [ReserveOrder]

    public init?(_ raw: JSONValue) {
        guard let id = raw["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        name = raw.text("name")
        note = raw.text("note")
        createdAt = raw.text("createdAt")
        orders = raw["orders"]?.arrayValues?.compactMap(ReserveOrder.init) ?? []
    }

    public var items: [ReserveItem] { orders.flatMap(\.items) }
    public var openOrders: [ReserveOrder] { orders.filter(\.isOpen) }
    public var completedOrders: [ReserveOrder] { orders.filter { !$0.isOpen }.reversed() }
    public var canDelete: Bool { orders.allSatisfy(\.canDelete) }
    var nextDue: String { openOrders.map(\.due).filter { !$0.isEmpty }.min() ?? "9999" }
}

public struct ReserveTarget: Equatable, Identifiable, Sendable {
    public let personID: String
    public let orderID: String
    public let name: String
    public let item: ReserveItem

    public var id: String { item.id }
    public var isMine: Bool { personID == ReserveLedger.mineID }
    public var foundLabel: String { isMine ? "已入手" : "已找到" }
    public var associationLabel: String { isMine ? "记为已入手" : "记为已找到" }
    public var matchTitle: String { isMine ? "这张你想要" : "这张有人预定" }
    public var matchMessage: String {
        let title = isMine ? "这张在你的想要清单里" : "\(name)预定了这张"
        let requirement = item.requirement.isEmpty ? "" : "　\(item.requirement)"
        return "\(title)\n\(isMine ? "想要" : "预定")：\(item.label)\(requirement)"
    }

    public init(personID: String, orderID: String, name: String, item: ReserveItem) {
        self.personID = personID
        self.orderID = orderID
        self.name = name
        self.item = item
    }

    public init(mine item: ReserveItem) {
        self.init(personID: ReserveLedger.mineID, orderID: ReserveLedger.mineID, name: "我", item: item)
    }
}

public struct ReserveLedger: Equatable, Sendable {
    public static let mineID = "me"
    public let revision: Int
    public let mine: [ReserveItem]
    public let people: [ReservePerson]

    public init(settings: JSONValue) {
        let raw = settings["reservations-v1"]
        revision = raw?["revision"]?.intValue ?? 0
        mine = raw?["mine"]?.arrayValues?.compactMap(ReserveItem.init) ?? []
        people = raw?["people"]?.arrayValues?.compactMap(ReservePerson.init) ?? []
    }

    public init(_ snapshot: LedgerSnapshot) { self.init(settings: snapshot.settings) }

    public var wanted: [ReserveItem] { mine.filter { $0.status == .wanted } }
    public var acquired: [ReserveItem] { mine.filter { $0.status != .wanted }.reversed() }
    public var customers: [ReservePerson] {
        people.sorted {
            let a = $0.openOrders.isEmpty
            let b = $1.openOrders.isEmpty
            if a != b { return !a }
            if $0.nextDue != $1.nextDue { return $0.nextDue < $1.nextDue }
            return $0.createdAt < $1.createdAt
        }
    }

    public var activeCount: Int { people.count { !$0.openOrders.isEmpty } }
    public var wantedCount: Int { people.reduce(0) { $0 + $1.items.count { $0.status == .wanted } } }
    public var foundCount: Int { people.reduce(0) { $0 + $1.items.count { $0.status == .found } } }

    public var targets: [ReserveTarget] {
        people.flatMap { person in
            person.orders.flatMap { order in
                order.items.map { ReserveTarget(personID: person.id, orderID: order.id, name: person.name, item: $0) }
            }
        } + mine.map(ReserveTarget.init(mine:))
    }
}

extension JSONValue {
    func text(_ key: String) -> String { self[key]?.stringValue ?? "" }
}
