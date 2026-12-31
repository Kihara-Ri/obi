// 限定单张与批量售出的库存范围，解读持久队列中的销售对象。对照 web/src/{forms/DetailDrawer,pages/BulkBar}.tsx。
import Foundation
import ObiCore

public extension TradeLedger {
    /// 单张可从国内或海外库存售出。批量条只接受国内库存入口，同页收藏的旧状态沿用库存分组。
    static func saleRecords(_ ids: [String], in snapshot: LedgerSnapshot, fromBulkBar: Bool) -> [Record]? {
        let modules = snapshot.modules.map(Modules.init)
        guard modules?.trading ?? true, !ids.isEmpty, fromBulkBar || ids.count == 1,
              Set(ids.map { Array($0.utf8) }).count == ids.count else { return nil }
        let indexed = index(snapshot)
        let selected = ids.compactMap { indexed[Array($0.utf8)] }
        let domesticOnly = fromBulkBar && (modules?.circulation ?? true)
        guard selected.count == ids.count,
              selected.allSatisfy({ $0.status == .domestic || (!domesticOnly && $0.status == .overseas) })
        else { return nil }
        return selected
    }
}

/// 队列只提取已提交正文的身份，金额和销售状态仍从服务器快照读取。
public enum TradeRequestTarget: Equatable, Sendable {
    /// 新售出的副本，with 是一起寄出的已有交易。
    case copies([String], with: [String] = [])
    case sale(String)
    /// 一次寄出的几笔交易。
    case sales([String])

    /// 这次写入会改动的已有交易。
    public var saleIDs: [String] {
        switch self {
        case .copies(_, let ids), .sales(let ids): ids
        case .sale(let id): [id]
        }
    }

    public init?(path: String, body: Data) {
        let trade = ["/api/sales", "/api/sale-update", "/api/sale-action"].contains(path)
        self.init(path: path, fields: trade ? try? JSONValue(data: body) : nil)
    }

    public init?(path: String, fields: JSONValue?) {
        guard ["/api/sales", "/api/sale-update", "/api/sale-action"].contains(path),
              let json = fields else { return nil }
        switch path {
        case "/api/sales":
            guard let values = json["ids"]?.arrayValues, !values.isEmpty else { return nil }
            let ids = values.compactMap(\.stringValue)
            guard values.count == ids.count else { return nil }
            self = .copies(ids, with: (json["shipWith"]?.arrayValues ?? []).compactMap(\.stringValue))
        default:
            if let ids = json["ids"]?.arrayValues?.compactMap(\.stringValue), !ids.isEmpty {
                self = .sales(ids)
                return
            }
            guard let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
            self = .sale(id)
        }
    }
}
