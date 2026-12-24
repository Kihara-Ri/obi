// 编辑委托客户称呼、备注与删除确认，对照 web/src/forms/ReservationForms.tsx。
import ObiReserve
import ObiSync
import SwiftUI

struct ReservePersonForm: View {
    let model: LedgerModel
    let revision: Int
    let person: ReservePerson
    @State private var name: String
    @State private var note: String

    init(model: LedgerModel, revision: Int, person: ReservePerson) {
        self.model = model
        self.revision = revision
        self.person = person
        _name = State(initialValue: person.name)
        _note = State(initialValue: person.note)
    }

    var body: some View {
        let waiting = ReserveQueue.reserve(model) != nil
        ReserveSheet(title: "编辑客户", submitTitle: "保存", canSubmit: ReserveCustomer.named(name).isValid && !waiting,
                     edited: name != person.name || note != person.note, height: 0.42,
                     submit: { try await enqueue(.savePerson(id: person.id, name: name, note: note)) },
                     extra: { perform in
            if person.canDelete {
                ReserveDeleteButton(message: ReservePresentation.personConfirmation(person)) {
                    perform { try await enqueue(.deletePerson(id: person.id)) }
                }
                .disabled(waiting)
            }
        }, fields: {
            Section {
                ReserveInputRow(title: "称呼", value: $name, prompt: "填写")
                ReserveInputRow(title: "备注", value: $note, prompt: "选填", axis: .vertical)
            } footer: {
                if !person.canDelete { ReserveHint("这位客户已有交付记录，不能删除。").obiFormMargin(top: 10) }
            }
        })
    }

    private func enqueue(_ action: ReserveAction) async throws {
        try await ReserveQueue.enqueue(model, action, revision: revision)
    }
}
