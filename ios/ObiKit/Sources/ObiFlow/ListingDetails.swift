// 上架状态和商品链接读取，对照 web/src/{forms/DetailDrawer.tsx,forms/detail/ManagePage.tsx,pages/ShelfPage.tsx}。
import Foundation
import ObiCore

public struct ListingDetails: Equatable, Sendable {
    public enum Action: Equatable, Sendable { case list, unlist }

    public let listed: Bool
    public let channel: String
    public let url: String
    public let canEdit: Bool
    public let product: ListingProductLink?

    public init(_ record: Record) {
        listed = record.listed == true
        channel = record.json["listingChannel"]?.stringValue ?? ""
        url = record.json["listingUrl"]?.stringValue ?? ""
        canEdit = listed && InventorySelection.selectableIDs(in: [record]).first != nil
        product = listed ? ListingProductLink(url, xianyuItemID: record.json["xianyuItemId"]?.stringValue) : nil
    }
}

public struct ListingProductLink: Equatable, Sendable {
    public let web: URL
    public let app: URL?

    public init?(_ link: String, xianyuItemID: String?) {
        guard let url = URL(string: link), let scheme = url.scheme?.lowercased(),
              ["https", "http"].contains(scheme), let host = url.host(), !host.isEmpty,
              url.user == nil, url.password == nil else { return nil }
        web = url
        // 和管理页一样采用服务器识别的编号，避免客户端自行放宽闲鱼链接的认定。
        if let id = xianyuItemID, id.wholeMatch(of: /[0-9]{1,32}/) != nil {
            app = URL(string: "fleamarket://awesome_detail?id=\(id)&flutter=true")
        } else {
            app = nil
        }
    }
}

/// 单张上架与取消上架沿用批量条的状态、模块和预定判定。
public struct ListingAvailability: Sendable {
    private let actions: [String: ListingDetails.Action]

    public init(records: [Record], snapshot: LedgerSnapshot) {
        self.init(records: records, context: InventoryContext(snapshot))
    }

    public init(records: [Record], context: InventoryContext) {
        var selection = InventorySelection()
        selection.toggleAll(in: records)
        var actions: [String: ListingDetails.Action] = [:]
        for shelf: InventoryShelf in [.domestic, .overseas] {
            for action in InventoryBulkAction.available(selection: selection, results: records,
                                                         shelf: shelf, context: context) {
                switch action.kind {
                case .list: for id in action.ids { actions[id] = .list }
                case .unlist: for id in action.ids { actions[id] = .unlist }
                default: break
                }
            }
        }
        self.actions = actions
    }

    public subscript(id: String) -> ListingDetails.Action? { actions[id] }

    public func canList(_ ids: [String]) -> Bool {
        !ids.isEmpty && ids.allSatisfy { actions[$0] == .list }
    }
}
