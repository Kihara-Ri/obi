// 创建运输与加入在途包裹，对照 web/src/forms/ShipForm.tsx 和 JoinShipmentForm.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct ShipFormView: View {
    let ledger: LedgerModel
    let ids: [String]
    let onQueue: () -> Void

    @AppStorage("shipCurrency") private var currency: Currency = .jpy
    @State private var form: ShipFormModel
    @State private var original: ShipmentDraft

    init(ledger: LedgerModel, ids: [String], onQueue: @escaping () -> Void) {
        self.ledger = ledger
        self.ids = ids
        self.onQueue = onQueue
        let saved = UserDefaults.standard.string(forKey: "shipCurrency").flatMap(Currency.init) ?? .jpy
        let draft = ShipmentDraft(currency: saved)
        _original = State(initialValue: draft)
        _form = State(initialValue: ShipFormModel(ids: ids, draft: draft))
    }

    var body: some View {
        @Bindable var form = form
        let read = ShipmentReadModel(snapshot: ledger.snapshot)
        let records = read.records(withIDs: ids)
        let quote = ShipmentQuoteTask(date: form.rateDate, ledger: ledger)
        FlowPanel(title: "打包运输", submitTitle: "创建运输",
                  canSubmit: records.count == ids.count && LedgerModules(modules: ledger.tables.modules).circulation,
                  edited: original != form.draft, ledger: ledger, request: form.save, onQueued: {
            currency = form.draft.currency
            onQueue()
        }) {
            ShipmentFields(draft: $form.draft, rateLine: form.rateLine(online: quote.available)) {
                VStack(alignment: .leading, spacing: 12) {
                    ShipmentNote(read.creationMessage(count: records.count))
                    FlowAlbums(records: records)
                }
                .obiFormMargin(bottom: 14)
            } note: {
                let preview = form.creationPreview
                VStack(alignment: .leading, spacing: 4) {
                    Text(preview.title).obiType(.control, .semibold).foregroundStyle(ObiInk.text).monospacedDigit()
                    Text(preview.detail).obiType(.caption).foregroundStyle(ObiInk.muted)
                }
                .contentTransition(.opacity).fixedSize(horizontal: false, vertical: true)
                .dashedNote(vertical: 10).ledgerAnimation(value: preview)
            }
        }
        .obiEditPanel()
        .ledgerAnimation(value: records)
        .task(id: quote) {
            guard let client = ledger.apiClient else { return }
            await form.refreshRate(using: ShipmentRateService(client: client), online: quote.available)
        }
    }
}

struct JoinShipmentView: View {
    let ledger: LedgerModel
    let ids: [String]
    let onQueue: () -> Void
    @State private var choice: String?
    @State private var picked = false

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
        let chosen = parcels.first { $0.id == choice }
        FlowPanel(title: "加入已有包裹", submitTitle: "加入包裹",
                  canSubmit: chosen != nil && records.count == ids.count && LedgerModules(modules: ledger.tables.modules).circulation,
                  edited: picked, ledger: ledger,
                  request: { try FlowPayload.joinShipment(id: chosen?.id ?? "", add: ids) }, onQueued: onQueue) {
            Section {} header: {
                VStack(alignment: .leading, spacing: 12) {
                    ShipmentNote(read.joinMessage(count: records.count))
                    FlowAlbums(records: records)
                    Text("选择包裹").obiSectionTitle().padding(.top, 8)
                    if parcels.isEmpty { ShipmentNote("当前没有在途包裹。").entryTransition() }
                    ForEach(parcels, id: \.id) { shipment in
                        JoinShipmentCard(shipment: shipment, selected: shipment.id == choice) {
                            choice = shipment.id
                            picked = true
                        }
                        .entryTransition()
                    }
                    if let chosen {
                        ShipmentNote(ShipmentPresentation(chosen).joinAllocation(adding: records.count)).entryTransition()
                    }
                }
                .obiFormMargin()
            }
        }
        .obiEditPanel()
        .ledgerAnimation(value: records)
        .ledgerAnimation(value: parcels)
        .ledgerAnimation(value: choice)
    }
}

private struct JoinShipmentCard: View {
    let shipment: Shipment
    let selected: Bool
    let select: () -> Void

    var body: some View {
        let info = ShipmentPresentation(shipment)
        Button(action: select) {
            VStack(alignment: .leading, spacing: 3) {
                Text(info.method).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                Text(info.joinDetail).obiType(.caption).monospacedDigit().foregroundStyle(ObiInk.muted)
            }
            .contentTransition(.opacity).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(ObiInk.track, in: .rect(cornerRadius: WebMetric.smallRadius))
            .overlay {
                RoundedRectangle(cornerRadius: WebMetric.smallRadius)
                    .strokeBorder(selected ? ObiInk.yellow : ObiInk.line, lineWidth: selected ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .ledgerAnimation(value: selected)
    }
}
