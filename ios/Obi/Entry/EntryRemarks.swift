// 备注保留本地输入原文，对照 web/src/forms/RecordForm.tsx 的副本与专辑备注。
import ObiEntry
import SwiftUI

struct EntryRemarks: View {
    let model: RecordEntryModel
    let focus: FocusState<EntryAnchor?>.Binding
    @State private var note: String
    @State private var noteAlbum: String

    init(model: RecordEntryModel, focus: FocusState<EntryAnchor?>.Binding) {
        self.model = model
        self.focus = focus
        _note = State(initialValue: model.draft.note)
        _noteAlbum = State(initialValue: model.draft.noteAlbum)
    }

    var body: some View {
        Section(formTitle: "备注") {
            remark("备注 · 这张副本", text: $note, anchor: .note)
                .onChange(of: note) { _, value in
                    if value != model.draft.note { model.setNote(value) }
                }
            remark("备注 · 这张专辑（所有副本共享）", text: $noteAlbum, anchor: .noteAlbum)
                .onChange(of: noteAlbum) { _, value in
                    if value != model.draft.noteAlbum { model.setNoteAlbum(value) }
                }
        }
    }

    private func remark(_ label: String, text: Binding<String>, anchor: EntryAnchor) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).obiType(.control, .medium).foregroundStyle(ObiInk.muted)
            TextField("", text: text, axis: .vertical)
                .accessibilityLabel(label).obiType(.body)
                .entryInputFocus(focus, at: anchor)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded {
            if focus.wrappedValue != anchor { focus.wrappedValue = anchor }
        })
        .ledgerAnimation(value: text.wrappedValue)
    }
}
