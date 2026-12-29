// 对照 ShelfPage.tsx 的行内售出与 BulkBar.tsx 的合单、交付。表单挂到库存页，左滑收起时仍保留当前副本。
import ObiCore
import ObiReserve
import ObiSync
import ObiTrade
import SwiftUI

struct StockSale: Identifiable {
    let id: String
    let records: [Record]
    let fromBulkBar: Bool
    /// 选中的全是同一位客户的预定时按交付登记，抵扣定金。
    let delivery: ReserveDelivery?

    static func eligible(_ record: Record, trading: Bool) -> Bool {
        trading && record.id != nil && (record.status == .domestic || record.status == .overseas)
    }

    static func title(reserved: Bool) -> String { reserved ? "交付" : TradePresentation.formTitle(bundle: false) }

    @MainActor init?(ids: [String], model: LedgerModel, fromBulkBar: Bool = false) {
        let queue = TradeQueuePresentation(model.pending)
        guard ids.allSatisfy({ queue.entry(forCopy: $0) == nil }),
              let records = TradeLedger.saleRecords(ids, in: model.snapshot, fromBulkBar: fromBulkBar) else { return nil }
        delivery = ReserveLedger(model.snapshot).delivery(for: ids, records: records)
        // 委托的改动还没同步完，定金和归属可能会变。
        guard delivery == nil || ReserveQueue.reserve(model) == nil else { return nil }
        id = ids.joined(separator: ",")
        self.records = records
        self.fromBulkBar = fromBulkBar
    }
}

struct StockSaleButton: View {
    let record: Record
    let model: LedgerModel
    let flow: InventoryFlowActions
    @Environment(\.reserveHolds) private var holds

    var body: some View {
        if let id = record.id, StockSale.eligible(record, trading: LedgerModules(modules: model.tables.modules).trading) {
            let title = StockSale.title(reserved: holds[id] != nil)
            Button(title) {
                flow.openSwipe = nil
                flow.sale = StockSale(ids: [id], model: model)
            }
                .accessibilityLabel("\(title)：\(record.title?.whenFilled ?? "未命名专辑")")
                .disabled(TradeQueuePresentation(model.pending).entry(forCopy: id) != nil
                    || holds[id] != nil && ReserveQueue.reserve(model) != nil)
        }
    }
}
