// 生成记录售出的网页 wire body，对照 web/src/forms/SaleForm.tsx 与 storage.py 的 sell。
import Foundation
import ObiCore

/// 可直接交给 LedgerModel.enqueue 的写请求。
public typealias TradeRequest = (path: String, body: Data, summary: String)

func tradeRequest<T: Encodable>(_ path: String, _ body: T, _ summary: String) throws -> TradeRequest {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return (path, try encoder.encode(body), summary)
}

/// 单张卖出和合单卖出的稳定请求体生成器。
public enum SalePayload {
    /// 用副本 ID 和专辑名生成单张卖出请求。
    public static func single(recordID: String, title: String, draft: SaleDraft) throws -> TradeRequest {
        try make(ids: [recordID], draft: draft, summary: "卖出 · \(title)")
    }

    /// 保留选择顺序，按副本 ID 提交每张的原币成交价。
    public static func bundle(recordIDs: [String], draft: SaleDraft) throws -> TradeRequest {
        guard recordIDs.count > 1 else { throw TradeIssue(.selection, "请选择要出售的专辑") }
        return try make(ids: recordIDs, draft: draft, summary: "合单 \(recordIDs.count) 张")
    }

    private static func make(ids: [String], draft: SaleDraft, summary: String) throws -> TradeRequest {
        if let issue = draft.issues(for: ids).first { throw issue }
        let costs = draft.effectiveCosts
        // 没填就不带字段。选「已发货」把售出日记为发货日，流转记录里才有这一步。
        let progress = draft.progress, waiting = progress.awaitingShip
        let sent = !waiting && draft.shipWith.isEmpty, held = draft.takesDeposit && progress.hasDeposit
        let body = Body(ids: ids, prices: draft.prices, date: draft.date, fees: costs.fees,
                        postage: costs.postage, packing: costs.packing, channel: draft.effectiveChannel,
                        address: draft.address, orderId: draft.orderID, note: draft.note,
                        currency: draft.currency, reservation: draft.delivery?.personID,
                        awaitingShip: waiting ? true : sent ? false : nil, shippedDate: sent ? draft.date : nil,
                        shipWith: waiting || draft.shipWith.isEmpty ? nil : draft.shipWith,
                        deposit: held ? progress.deposit : nil,
                        due: held && waiting && !progress.due.isEmpty ? progress.due : nil,
                        buyer: waiting && draft.delivery == nil && !progress.buyer.isEmpty ? progress.buyer : nil)
        return try tradeRequest("/api/sales", body, summary)
    }

    private struct Body: Encodable {
        let ids: [String]
        let prices: [String: String]
        let date: String
        let fees: String
        let postage: String
        let packing: String
        let channel: String
        let address: String
        let orderId: String
        let note: String
        let currency: Currency
        let reservation: String?
        let awaitingShip: Bool?
        let shippedDate: String?
        let shipWith: [String]?
        let deposit: String?
        let due: String?
        let buyer: String?
    }
}
