// 绑定包裹字段和副本增减，对照 web/src/forms/ShipmentEditForm.tsx、shipShared.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct ShipmentEditView: View {
    let ledger: LedgerModel
    @State private var form: ShipmentEditModel
    @State private var submission = FlowSubmission()
    @Environment(\.dismiss) private var dismiss

    init(ledger: LedgerModel, shipment: Shipment) {
        self.ledger = ledger
        _form = State(initialValue: ShipmentEditModel(shipment: shipment))
    }

    var body: some View {
        @Bindable var form = form
        let read = ShipmentReadModel(snapshot: ledger.snapshot)
        let members = read.copies(in: form.shipment).map(\.record)
        let added = read.records(withIDs: form.added)
        let candidates = form.candidates(in: ledger.snapshot.records.map(Record.init))
        let quote = ShipmentQuoteTask(date: form.rateDate, ledger: ledger)
        let current = form.shipment.id.flatMap(read.shipment(id:))
        ObiForm {
            ShipmentFields(draft: $form.draft, rateLine: form.rateLine(online: quote.available))
            Section {
                ForEach(members, id: \.id) { record in
                    if let id = record.id {
                        ShipmentMemberRow(record: record, action: form.removed.contains(id) ? "保留" : "移出") {
                            form.toggleRemove(id: id)
                        }
                    }
                }
                ForEach(added, id: \.id) { record in
                    ShipmentMemberRow(record: record, action: "取消添加") { form.toggleAdd(record) }
                        .entryTransition()
                }
                Button(form.isPicking ? "收起" : "添加专辑",
                       icon: form.isPicking ? "chevron.up" : .web(.plus)) { form.isPicking.toggle() }
                    .contentTransition(.opacity)
                if form.isPicking {
                    if candidates.isEmpty { Text("海外库存里没有可加入的专辑。").entryTransition() }
                    ForEach(candidates, id: \.id) { record in
                        FlowSelectionRow(selected: record.id.map(form.added.contains) == true,
                                         toggle: { form.toggleAdd(record) }) {
                            FlowCopyTitle(record: record)
                        }
                        .entryTransition()
                    }
                }
            } header: {
                Text("包内专辑 · \(form.count) 张").obiSectionTitle().contentTransition(.numericText())
            } footer: {
                Text("修改运费、打包费、关税或日元发货日期会重算成本分摊。")
            }
        }
        .navigationTitle("编辑包裹")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: quote) {
            guard let client = ledger.apiClient else { return }
            await form.refreshRate(using: ShipmentRateService(client: client), online: quote.available)
        }
        .ledgerAnimation(value: form.isPicking)
        .ledgerAnimation(value: form.removed)
        .ledgerAnimation(value: members)
        .ledgerAnimation(value: candidates)
        .ledgerAnimation(value: added)
        .flowToolbar(title: "保存修改", disabled: !form.canSubmit || current?.status != "transit",
                     submission: submission, dirty: form.isEdited, cancel: { dismiss() }) {
            Task { if await submission.send(form.save, to: ledger) { dismiss() } }
        }
    }
}

private struct ShipmentMemberRow: View {
    let record: Record
    let action: String
    let toggle: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { FlowCopyTitle(record: record); Spacer(); button }
            VStack(alignment: .leading) { FlowCopyTitle(record: record); button }
        }
    }

    private var button: some View {
        Button(action, action: toggle)
            .buttonStyle(.borderless)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("\(action) \(record.title ?? "未命名专辑")")
            .contentTransition(.opacity)
    }
}
