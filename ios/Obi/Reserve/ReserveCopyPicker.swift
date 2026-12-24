// 从库存或在途选择实际副本，对照 web/src/forms/ReserveFound.tsx。
import ObiCore
import ObiReserve
import ObiSync
import SwiftUI

struct ReserveCopyPicker: View {
    let target: ReserveTarget
    let records: [Record]
    let model: LedgerModel
    let covers: CoverLoader?
    let revision: Int
    let linked: () -> Void
    let addRecord: () -> Void

    @State private var selected: String?

    init(target: ReserveTarget, records: [Record], model: LedgerModel, covers: CoverLoader?, revision: Int,
         linked: @escaping () -> Void, addRecord: @escaping () -> Void) {
        self.target = target
        self.records = records
        self.model = model
        self.covers = covers
        self.revision = revision
        self.linked = linked
        self.addRecord = addRecord
        _selected = State(initialValue: ReserveRules.preselectedCopy(in: records, item: target.item))
    }

    var body: some View {
        ReserveSheet(title: target.isMine ? "入手了" : "找到了", submitTitle: target.associationLabel,
                     canSubmit: selected != nil && ReserveQueue.reserve(model) == nil,
                     height: records.count > 2 ? nil : 0.5, submit: submit) {
            Section {} header: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("库里已有").obiType(.control).foregroundStyle(ObiInk.muted)
                    ForEach(records, id: \.id) { record in
                        ObiPickCard(on: selected == record.id) { selected = record.id } label: {
                            SaleAlbumLine(record: record, showsCost: false)
                        }
                        .entryTransition()
                    }
                    Button(action: addRecord) {
                        Label("入库新的一张", icon: .web(.plus), size: 15).obiType(.control).foregroundStyle(ObiInk.link)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .obiFormMargin()
            }
        }
        .ledgerAnimation(value: records)
    }

    private func submit() async throws {
        let latest = ReserveLedger(model.snapshot)
        guard let selected, let copy = model.snapshot.records.map(Record.init).first(where: { $0.id == selected }),
              let current = latest.targets.first(where: { $0.id == target.id && $0.personID == target.personID }),
              ReserveRules.canAssociate(copy, to: current, in: latest) else { throw ReserveSubmissionError.selectionChanged }
        try await ReserveQueue.enqueue(model, .found(current, recordID: selected), revision: revision)
        linked()
    }
}
