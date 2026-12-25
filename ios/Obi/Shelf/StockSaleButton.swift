// 对照 ShelfPage.tsx 的行内售出。表单挂到库存页，左滑收起时仍保留当前副本。
import ObiCore
import ObiSync
import ObiTrade
import SwiftUI

struct StockSale: Identifiable {
    let id: String
    let records: [Record]

    static func eligible(_ record: Record, trading: Bool) -> Bool {
        trading && record.id != nil && (record.status == .domestic || record.status == .overseas)
    }

    @MainActor init?(id: String, model: LedgerModel) {
        guard TradeQueuePresentation(model.pending).entry(forCopy: id) == nil,
              let records = TradeLedger.saleRecords([id], in: model.snapshot, fromBulkBar: false) else { return nil }
        self.id = id
        self.records = records
    }
}

struct StockSaleButton: View {
    let record: Record
    let model: LedgerModel
    let flow: InventoryFlowActions

    var body: some View {
        if let id = record.id, StockSale.eligible(record, trading: LedgerModules(modules: model.tables.modules).trading) {
            Button("记录售出") {
                flow.openSwipe = nil
                flow.sale = StockSale(id: id, model: model)
            }
                .accessibilityLabel("记录售出：\(record.title?.whenFilled ?? "未命名专辑")")
                .disabled(TradeQueuePresentation(model.pending).entry(forCopy: id) != nil)
        }
    }
}
