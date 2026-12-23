// 创建运输与加入在途包裹，对照 web/src/forms/ShipForm.tsx 和 JoinShipmentForm.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct ShipFormView: View {
    let ledger: LedgerModel
    let ids: [String]
    let onQueue: () -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("shipCurrency") private var currency: Currency = .jpy
    @State private var form: ShipFormModel?
    @State private var original: ShipmentDraft?
    @State private var submission = FlowSubmission()

    var body: some View {
        Group {
            if let form {
                contents(form)
            } else {
                ProgressView().entryTransition()
            }
        }
        .navigationTitle("打包运输")
        .navigationBarTitleDisplayMode(.inline)
        .ledgerAnimation(value: form != nil)
        .task {
            if form == nil {
                let draft = ShipmentDraft(currency: currency)
                original = draft
                form = ShipFormModel(ids: ids, draft: draft)
            }
        }
    }

    private func contents(_ form: ShipFormModel) -> some View {
        @Bindable var form = form
        let read = ShipmentReadModel(snapshot: ledger.snapshot)
        let records = read.records(withIDs: ids)
        let quote = ShipmentQuoteTask(date: form.rateDate, ledger: ledger)
        return ObiForm {
            Section {
                Text(read.creationMessage(count: records.count))
                ShipmentCopyTitles(records: records)
            }
            ShipmentFields(draft: $form.draft, rateLine: form.rateLine(online: quote.available))
        }
        .ledgerAnimation(value: records)
        .task(id: quote) {
            guard let client = ledger.apiClient else { return }
            await form.refreshRate(using: ShipmentRateService(client: client), online: quote.available)
        }
        .flowToolbar(title: "创建运输", disabled: records.count != ids.count || !LedgerModules(ledger.snapshot).circulation,
                     submission: submission, dirty: original != form.draft, cancel: { dismiss() }) {
            Task {
                if await submission.send(form.save, to: ledger) {
                    currency = form.draft.currency
                    onQueue()
                    dismiss()
                }
            }
        }
    }
}

struct JoinShipmentView: View {
    let ledger: LedgerModel
    let ids: [String]
    let onQueue: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var choice: String?
    @State private var picked = false
    @State private var submission = FlowSubmission()

    init(ledger: LedgerModel, ids: [String], onQueue: @escaping () -> Void) {
        self.ledger = ledger
        self.ids = ids
        self.onQueue = onQueue
        _choice = State(initialValue: ShipmentReadModel(snapshot: ledger.snapshot).defaultJoinID)
    }

    var body: some View {
        let read = ShipmentReadModel(snapshot: ledger.snapshot)
        let records = read.records(withIDs: ids)
        let parcels = read.joinCandidates
        let chosen = parcels.first { $0.id == choice }?.id
        ObiForm {
            Section {
                Text(read.joinMessage(count: records.count))
                ShipmentCopyTitles(records: records)
            }
            Section(title: "选择包裹") {
                if parcels.isEmpty { Text("当前没有在途包裹。").entryTransition() }
                ForEach(parcels, id: \.id) { shipment in
                    JoinShipmentRow(shipment: shipment, selected: shipment.id == choice) {
                        choice = shipment.id
                        picked = true
                    }
                }
            }
            if chosen != nil {
                Text("运输费用总额不变，保存后重新分摊。")
                    .obiType(.control).foregroundStyle(.secondary).entryTransition()
            }
        }
        .navigationTitle("加入已有包裹")
        .navigationBarTitleDisplayMode(.inline)
        .ledgerAnimation(value: records)
        .ledgerAnimation(value: parcels)
        .ledgerAnimation(value: choice)
        .flowToolbar(title: "加入包裹", disabled: chosen == nil || records.count != ids.count ||
                     !LedgerModules(ledger.snapshot).circulation, submission: submission, dirty: picked, cancel: { dismiss() }) {
            guard let chosen else { return }
            Task {
                if await submission.send({ try FlowPayload.joinShipment(id: chosen, add: ids) }, to: ledger) {
                    onQueue()
                    dismiss()
                }
            }
        }
    }
}

private struct JoinShipmentRow: View {
    let shipment: Shipment
    let selected: Bool
    let select: () -> Void

    var body: some View {
        let info = ShipmentPresentation(shipment)
        Button(action: select) {
            VStack(alignment: .leading) {
                Label(info.method, systemImage: selected ? "checkmark.circle.fill" : "circle")
                if let batch = info.batch { Text(batch) }
                if let date = info.shipped { Text(date) }
                Text("\(info.count) 张 · 运费 \(info.freight)")
                if let duty = info.dutyLines { Text("关税 \(duty.main)") }
                if let amount = info.packing { Text("打包 \(amount)") }
            }
            .fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ShipmentCopyTitles: View {
    let records: [Record]

    var body: some View {
        ForEach(records, id: \.id) { record in FlowCopyTitle(record: record).entryTransition() }
    }
}
