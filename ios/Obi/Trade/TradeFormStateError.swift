// 提交前核对当前模块、销售状态和队列，对照 web/src/pages/SaleCard.tsx 与 D-066。
import Foundation
import ObiCore
import ObiSync
import ObiTrade

enum TradeFormStateError: LocalizedError {
    case selectionChanged, saleChanged

    var errorDescription: String? {
        switch self {
        case .selectionChanged: "所选副本的状态已变化，请关闭表单后重新选择。"
        case .saleChanged: "这笔交易的状态已变化，请关闭表单后查看最新状态。"
        }
    }

    @MainActor
    static func check(_ action: SaleAction, saleID: String?, in ledger: LedgerModel) throws {
        try check(action, saleID: saleID, snapshot: ledger.snapshot, pending: ledger.pending)
    }

    static func check(_ action: SaleAction, saleID: String?, snapshot: LedgerSnapshot,
                      pending: [PendingOperation]) throws {
        guard LedgerModules(snapshot).trading, let saleID,
              TradeQueuePresentation(pending).entry(forSale: saleID) == nil,
              let sale = snapshot.sales.lazy.map(Sale.init).first(where: { $0.id?.utf8.elementsEqual(saleID.utf8) == true }),
              sale.allowedActions.contains(action) else { throw Self.saleChanged }
    }
}
