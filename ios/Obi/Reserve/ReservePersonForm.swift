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
    @State private var showDelete = false
    @State private var deleting = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(model: LedgerModel, revision: Int, person: ReservePerson) {
        self.model = model
        self.revision = revision
        self.person = person
        _name = State(initialValue: person.name)
        _note = State(initialValue: person.note)
    }

    var body: some View {
        ReserveSheet(title: "编辑客户", submitTitle: "保存",
                     canSubmit: ReserveCustomer.named(name).isValid && ReserveQueue.reserve(model) == nil && !deleting,
                     submit: { try await ReserveQueue.enqueue(model, .savePerson(id: person.id, name: name, note: note), revision: revision) }) {
            ReserveInputRow(title: "称呼", value: $name, prompt: "填写")
            ReserveInputRow(title: "备注", value: $note, prompt: "选填", axis: .vertical)
            if person.canDelete {
                Button("删除", role: .destructive) { showDelete = true }
                    .disabled(deleting || ReserveQueue.reserve(model) != nil)
            } else {
                Text("这位客户已有交付记录，不能删除。").foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.secondary).entryTransition() }
        }
        .ledgerAnimation(value: error)
        .confirmationDialog(ReservePresentation.personConfirmation(person), isPresented: $showDelete,
                            titleVisibility: .visible) {
            Button("删除", role: .destructive) { delete() }
            Button("取消", role: .cancel) {}
        }
        .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
    }

    private func delete() {
        deleting = true
        Task {
            defer { deleting = false }
            do {
                try await ReserveQueue.enqueue(model, .deletePerson(id: person.id), revision: revision)
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
