// 为委托或买入草稿预填现有录入草稿，对照 web/src/forms/record/{ReserveLink,DraftLink}.tsx。
import Foundation
import ObiCore

public struct EntryPrefill: Sendable {
    public let title: String
    public let artist: String
    public var currency: Currency?
    public var price: String?
    public var postage: String?
    public var date: String?
    public var location: String?
    public var note: String?

    public init(title: String, artist: String) {
        self.title = title
        self.artist = artist
    }
}

public extension RecordEntryModel {
    func applyPrefill(_ input: EntryPrefill) {
        if draft.title.isEmpty && draft.artist.isEmpty {
            draft.title = input.title
            draft.artist = input.artist
        }
        if let note = input.note { draft.note = note }
        guard modules.acquisition else { return }
        if let currency = input.currency {
            draft.currency = currency
            draft.status = RecordDraft.defaultStatus(modules: modules, currency: currency)
        }
        if let price = input.price { draft.price = price }
        if let postage = input.postage { draft.buyPostage = postage }
        if let date = input.date { draft.date = date }
        if let location = input.location { draft.location = location }
    }

    func save(purchaseDraftID id: String) throws -> (path: String, body: Data, summary: String) {
        let request = try save()
        let body = try JSONValue(data: request.body).withText("purchaseDraft", id).sortedKeys.encoded()
        if body.count > 50 * 1024 * 1024 { throw RecordEntryError.bodyTooLarge }
        return (request.path, body, request.summary)
    }
}
