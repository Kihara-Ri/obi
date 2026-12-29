// 同款待确认草稿候选和批次实付展示，合并需用户确认实物完全一致。
import ObiCore
import ObiEntry
import ObiReserve

enum BatchQuantityPresentation {
    static func matching(_ draft:PurchaseDraft, among drafts:[PurchaseDraft]) -> [PurchaseDraft] {
        drafts.filter { d in d.id != draft.id && d.artist == draft.artist && d.title == draft.title &&
            d.currency == draft.currency && d.price == draft.price && d.date == draft.date && d.location == draft.location &&
            d.condition == draft.condition && d.barcode == draft.barcode && d.catalogNumber == draft.catalogNumber &&
            d.buyPostage == draft.buyPostage && d.wantedItemID == draft.wantedItemID }
    }
    static func leaders(_ drafts:[PurchaseDraft])->[PurchaseDraft] {
        drafts.enumerated().filter { i,d in matching(d,among:Array(drafts.prefix(i))).isEmpty }.map(\.element)
    }
    static func paid(index:Int, rows:[JSONValue], items:[JSONValue]?, common:BatchPurchase)->String? {
        guard let items,rows.indices.contains(index) else {return nil}
        let start=BatchPurchase.count(Array(rows.prefix(index)))
        let end=start+BatchPurchase.quantity(rows[index])
        guard end<=items.count else {return nil}
        return try? common.paidTotal(Array(items[start..<end]))
    }
}
