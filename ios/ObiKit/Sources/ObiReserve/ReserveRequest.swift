// 委托写操作请求，与 web/src/forms/ReservationForms.tsx、ReservationOrderForm.tsx 和 domain_reservation_ops.py 对照。
import Foundation
import ObiCore

public struct ReserveAlbumInput: Equatable, ReserveArtistEntry, Sendable {
    public var title = ""
    public var artist = ""
    public var requirement = ""
    public var note = ""
    public var deposit = ""
    public var price = ""
    public var postage = ""
    public var packing = ""
    public var albumID: String?
    public var source: String?
    public var year: String?
    public var cover: String?

    public init() {}

    public init(_ item: ReserveItem) {
        title = item.title
        artist = item.artist
        requirement = item.requirement
        note = item.note
        deposit = item.deposit?.original ?? ""
        price = item.price?.original ?? ""
        postage = item.postage?.original ?? ""
        packing = item.packing?.original ?? ""
    }

    public var hasName: Bool { !title.trimmed.isEmpty || !artist.trimmed.isEmpty }

    /// editing：改已有条目时价格与费用连空值一起带上（空 = 去掉），新增的条目还没有这几项。
    func fields(mine: Bool, editing: Bool = false) -> [String: JSONValue] {
        var fields = ["title": title, "artist": artist, "requirement": requirement, "note": note]
        if !mine {
            fields["deposit"] = deposit
            if editing { fields.merge(["price": price, "postage": postage, "packing": packing]) { $1 } }
        }
        if let albumID, let source {
            fields["albumId"] = albumID
            fields["source"] = source
            fields["year"] = year
            fields["cover"] = cover
        }
        return fields.mapValues(JSONValue.string)
    }
}

public enum ReserveCustomer: Equatable, Sendable {
    case existing(String), named(String)

    public var isValid: Bool {
        switch self {
        case .existing(let id): !id.isEmpty
        case .named(let name): !name.trimmed.isEmpty
        }
    }

    var fields: [String: JSONValue] {
        switch self {
        case .existing(let id): ["id": .string(id)]
        case .named(let name): ["name": .string(name)]
        }
    }
}

public struct ReserveOrderInput: Equatable, Sendable {
    public var due: String
    public var note: String
    public var legacy: String
    public var deposits: [String: String]

    public init(_ order: ReserveOrder? = nil) {
        due = order?.due ?? ""
        note = order?.note ?? ""
        legacy = order?.legacyDeposit?.original ?? ""
        deposits = Dictionary(uniqueKeysWithValues: (order?.items ?? []).map { ($0.id, $0.deposit?.original ?? "") })
    }

    var fields: [String: JSONValue] {
        ["due": .string(due), "note": .string(note), "deposit": .string(legacy)]
    }
}

public struct ReserveRequest: Equatable, Sendable {
    public static let reservationsPath = "/api/reservations"
    public static let discardPath = "/api/purchase-drafts/discard"
    public let path: String
    public let body: Data
    public let summary: String

    public static func discard(_ id: String) throws -> Self {
        .init(path: discardPath, body: try reserveObject(["id": .string(id)]).encoded(), summary: "丢弃买入草稿")
    }
}

public enum ReserveAction: Equatable, Sendable {
    case newOrder(ReserveCustomer, ReserveOrderInput, [ReserveAlbumInput])
    case saveOrder(personID: String, orderID: String, ReserveOrderInput)
    case deleteOrder(personID: String, orderID: String)
    case savePerson(id: String, name: String, note: String)
    case deletePerson(id: String)
    case addItems(personID: String, orderID: String, [ReserveAlbumInput])
    case saveItem(ReserveTarget, ReserveAlbumInput)
    case deleteItem(ReserveTarget)
    case found(ReserveTarget, recordID: String?)
    case unlink(ReserveTarget)

    public func request(revision: Int) throws -> ReserveRequest {
        let action: String, fields: [String: JSONValue], summary: String
        switch self {
        case .newOrder(let customer, let order, let albums):
            action = "new_order"; summary = "已添加委托"
            fields = ["customer": reserveObject(customer.fields), "order": reserveObject(order.fields),
                      "items": Self.items(albums, mine: false)]
        case .saveOrder(let person, let id, let order):
            action = "save_order"; summary = "委托已保存"
            var edit = order.fields
            edit["id"] = .string(id)
            edit["deposits"] = reserveObject(order.deposits.mapValues(JSONValue.string))
            fields = ["personId": .string(person), "order": reserveObject(edit)]
        case .deleteOrder(let person, let id):
            action = "delete_order"; summary = "委托已删除"
            fields = ["personId": .string(person), "orderId": .string(id)]
        case .savePerson(let id, let name, let note):
            action = "save_person"; summary = "编辑客户"
            fields = ["person": reserveObject(["id": .string(id), "name": .string(name), "note": .string(note)])]
        case .deletePerson(let id):
            action = "delete_person"; summary = "删除客户"
            fields = ["personId": .string(id)]
        case .addItems(let person, let id, let albums):
            action = "add_items"; summary = "添加 \(albums.count(where: \.hasName)) 张"
            fields = ["personId": .string(person), "orderId": .string(id),
                      "items": Self.items(albums, mine: person == ReserveLedger.mineID)]
        case .saveItem(let target, let item):
            action = "save_item"; summary = "编辑专辑　\(target.item.label)"
            var edit = item.fields(mine: target.isMine, editing: true)
            edit["id"] = .string(target.id)
            fields = ["personId": .string(target.personID), "orderId": .string(target.orderID),
                      "item": reserveObject(edit)]
        case .deleteItem(let target):
            action = "delete_item"; summary = "删除　\(target.item.label)"
            fields = Self.targetFields(target)
        case .found(let target, let recordID):
            action = "found"; summary = "\(target.associationLabel)　\(target.item.label)"
            fields = Self.targetFields(target).merging(["recordId": recordID.map(JSONValue.string) ?? .null]) { $1 }
        case .unlink(let target):
            action = "unlink"; summary = "取消关联　\(target.item.label)"
            fields = Self.targetFields(target)
        }
        let body = fields.merging(["action": .string(action), "expectedRevision": .number(String(revision))]) { $1 }
        return .init(path: ReserveRequest.reservationsPath, body: try reserveObject(body).encoded(), summary: summary)
    }

    private static func items(_ albums: [ReserveAlbumInput], mine: Bool) -> JSONValue {
        .array(albums.filter(\.hasName).map { reserveObject($0.fields(mine: mine)) })
    }

    private static func targetFields(_ target: ReserveTarget) -> [String: JSONValue] {
        ["personId": .string(target.personID), "itemId": .string(target.id)]
    }
}

func reserveObject(_ fields: [String: JSONValue]) -> JSONValue {
    .object(fields.sorted { $0.key < $1.key }.map { JSONMember($0.key, $0.value) })
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
