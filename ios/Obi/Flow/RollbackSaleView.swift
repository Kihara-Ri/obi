// 从回滚预检进入售出单和退款退货入口，对照 web/src/pages/SaleDrawer.tsx 和 forms/ConfirmForm.tsx。
import ObiCore
import ObiSync
import ObiTrade
import SwiftUI

struct RollbackSaleView: View {
    let id: String
    let ledger: LedgerModel
    let covers: CoverLoader?

    @State private var refund: SaleConfirmationModel?

    var body: some View {
        let sale = ledger.snapshot.sales.lazy.map(Sale.init).first { $0.id == id }
        let enabled = LedgerModules(ledger.snapshot).trading
        let operations = FlowQueuePresentation.operations(ledger.pending, paths: ["/api/sale-action"], id: id)
        List {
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
                    Button("退款 / 退货") { refund = SaleConfirmationModel(action: .refund, sale: sale) }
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
            if let refund { NavigationStack { RollbackSaleRefundView(ledger: ledger, form: refund) } }
        }
    }
}

private struct RollbackSaleRefundView: View {
    let ledger: LedgerModel
    @Bindable var form: SaleConfirmationModel

    @Environment(\.dismiss) private var dismiss
    @State private var submission = FlowSubmission()

    var body: some View {
        let modules = LedgerModules(ledger.snapshot)
        Form {
            Picker("退款场景", selection: $form.mode) {
                Text("选择场景").tag(SaleRefundMode?.none)
                Text("还没发货 · 退款").tag(SaleRefundMode?.some(.unshipped))
                Text("已发货 · 退货").tag(SaleRefundMode?.some(.returned))
            }
            Text(RefundCopy.hint(mode: form.mode, circulation: modules.circulation))
                .font(.footnote).foregroundStyle(.secondary).contentTransition(.opacity)
            TextField("退款总额（元）", text: $form.refund).keyboardType(.decimalPad)
            if form.showsReturnPostage {
                TextField("寄回运费（元）", text: $form.returnPostage)
                    .keyboardType(.decimalPad)
                    .entryTransition()
            }
            FlowDateField(title: "处理日期", text: $form.date)
        }
        .navigationTitle("退款 / 退货")
        .navigationBarTitleDisplayMode(.inline)
        .ledgerAnimation(value: form.mode)
        .flowToolbar(title: form.confirmationTitle, disabled: form.mode == nil || !modules.trading,
                     submission: submission, cancel: { dismiss() }) {
            Task { if await submission.send(form.save, to: ledger) { dismiss() } }
        }
    }
}
