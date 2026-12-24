// 绑定包裹字段和副本增减，对照 web/src/forms/ShipmentEditForm.tsx、shipShared.tsx。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct ShipmentEditView: View {
    let ledger: LedgerModel
    @State private var form: ShipmentEditModel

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
        FlowPanel(title: "编辑包裹", submitTitle: "保存修改", canSubmit: form.canSubmit && current?.status == "transit",
                  edited: form.isEdited, ledger: ledger, request: form.save) {
            ShipmentFields(draft: $form.draft, rateLine: form.rateLine(online: quote.available))
            Section {} header: {
                VStack(alignment: .leading, spacing: 10) {
                    Text("包内专辑 · \(form.count) 张").obiSectionTitle().contentTransition(.numericText())
                    ForEach(members, id: \.id) { record in
                        if let id = record.id {
                            let out = form.removed.contains(id)
                            ShipmentMemberRow(record: record, action: out ? "保留" : "移出", removed: out) { form.toggleRemove(id: id) }
                        }
                    }
                    ForEach(added, id: \.id) { record in
                        ShipmentMemberRow(record: record, action: "取消") { form.toggleAdd(record) }.entryTransition()
                    }
                    Button { form.isPicking.toggle() } label: {
                        Text(form.isPicking ? "收起" : "＋ 添加专辑").obiType(.control, .medium).foregroundStyle(ObiInk.text)
                            .contentTransition(.opacity).frame(maxWidth: .infinity, minHeight: 42)
                            .obiPanel(10, fill: ObiInk.track).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityValue(form.isPicking ? "已展开" : "已收起")
                    if form.isPicking { picker(candidates).entryTransition() }
                    ShipmentNote(form.allocationLine).padding(.top, 4)
                }
                .obiFormMargin()
            }
        }
        .obiEditPanel()
        .task(id: quote) {
            guard let client = ledger.apiClient else { return }
            await form.refreshRate(using: ShipmentRateService(client: client), online: quote.available)
        }
        .ledgerAnimation(value: form.isPicking)
        .ledgerAnimation(value: form.removed)
        .ledgerAnimation(value: members)
        .ledgerAnimation(value: candidates)
        .ledgerAnimation(value: added)
    }

    private func picker(_ candidates: [Record]) -> some View {
        VStack(spacing: 8) {
            if candidates.isEmpty { ShipmentNote("海外库存里没有可加入的专辑。").entryTransition() }
            ForEach(candidates, id: \.id) { record in
                ObiPickCard(on: record.id.map(form.added.contains) == true) { form.toggleAdd(record) } label: {
                    SaleAlbumLine(record: record, showsCost: false)
                }
                .entryTransition()
            }
        }
    }
}

private struct ShipmentMemberRow: View {
    let record: Record
    let action: String
    var removed = false
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            SaleAlbumLine(record: record, showsCost: false).opacity(removed ? 0.4 : 1).strikethrough(removed)
            Button(action: toggle) {
                Text(action).obiType(.control, .medium).foregroundStyle(ObiInk.text).contentTransition(.opacity)
                    .padding(.horizontal, 14).frame(minHeight: 38).obiPanel(10, fill: ObiInk.track).contentShape(Rectangle())
            }
            .buttonStyle(.plain).fixedSize()
            .accessibilityLabel("\(action) \(record.title ?? "未命名专辑")")
        }
        .ledgerAnimation(value: removed)
    }
}
