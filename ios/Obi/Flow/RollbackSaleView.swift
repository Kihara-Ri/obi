// 从回滚预检进入售出单；退款退货复用交易界面的 SaleConfirmationSheet。对照 web/src/pages/SaleDrawer.tsx 和 forms/ConfirmForm.tsx。
import ObiCore
import ObiSync
import ObiTrade
import SwiftUI

struct RollbackSaleView: View {
    let id: String
    let ledger: LedgerModel
    let covers: CoverLoader?

    @State private var refund: Sale?

    var body: some View {
        let sale = ledger.snapshot.sales.lazy.map(Sale.init).first { $0.id == id }
        let enabled = LedgerModules(ledger.snapshot).trading
        let operations = FlowQueuePresentation.operations(ledger.pending, paths: ["/api/sale-action"], id: id)
        ObiList {
            if enabled, let sale {
                if let date = sale.date { LabeledContent("售出日期", value: date) }
                if let gross = sale.gross { LabeledContent("成交", value: gross.formatted(as: .cny)) }
                ForEach(TradeLedger.details(of: sale, in: ledger.snapshot), id: \.item.recordId) { detail in
                    if let record = detail.record, let recordID = record.id {
                        NavigationLink(value: CopyLink(recordID)) {
                            CopyRow(record: record, covers: covers, lastSynced: ledger.lastSynced,
                                    amount: detail.item.net?.formatted(as: .cny), amountLabel: "到手")
                        }
                    }
                }
                if sale.allowedActions.contains(.refund) {
                    Button("退款 / 退货") { refund = sale }
                        .disabled(operations.contains { $0.state == .waiting })
                        .entryTransition()
                }
                FlowQueueStatus(ledger: ledger, operations: operations)
            } else {
                ContentUnavailableView("这笔交易已不存在。", systemImage: "tray").entryTransition()
            }
        }
        .navigationTitle("售出单")
        .navigationBarTitleDisplayMode(.inline)
        .ledgerAnimation(value: sale)
        .ledgerAnimation(value: operations)
        .ledgerAnimation(value: enabled)
        .sheet(isPresented: Binding(
            get: { refund != nil },
            set: { if !$0 { refund = nil } }
        )) {
            if let refund {
                SaleConfirmationSheet(ledger: ledger, card: TradeLedger.card(for: refund, in: ledger.snapshot,
                                                                               today: TradeRules.today()), action: .refund)
            }
        }
    }
}

