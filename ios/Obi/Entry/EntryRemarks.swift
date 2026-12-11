// 备注由各自的本地字符串驱动，原文单向交给副本草稿。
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
        Section("备注") {
            VStack(alignment: .leading) {
                Text("备注 · 这张副本").font(.subheadline)
                TextField("", text: $note, axis: .vertical)
                    .accessibilityLabel("备注 · 这张副本")
                    .entryInputFocus(focus, at: .note)
                    .onChange(of: note) { _, value in
                        if value != model.draft.note { model.setNote(value) }
                    }
            }
            .ledgerAnimation(value: note)
            VStack(alignment: .leading) {
                Text("备注 · 这张专辑（所有副本共享）").font(.subheadline)
                TextField("", text: $noteAlbum, axis: .vertical)
                    .accessibilityLabel("备注 · 这张专辑（所有副本共享）")
                    .entryInputFocus(focus, at: .noteAlbum)
                    .onChange(of: noteAlbum) { _, value in
                        if value != model.draft.noteAlbum { model.setNoteAlbum(value) }
                    }
            }
            .ledgerAnimation(value: noteAlbum)
        }
    }
}
