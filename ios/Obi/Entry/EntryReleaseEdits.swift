// 已绑定版本的可更正字段与同版补全，对照 web/src/forms/record/{ReleaseDetails,pickRelease}。
import ObiEntry
import SwiftUI

struct EntryReleaseEdits: View {
    let model: RecordEntryModel
    let focus: FocusState<EntryAnchor?>.Binding
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding
    let onError: (String) -> Void

    @State private var opened = false

    var body: some View {
        let fields = EditableReleaseField.fields(for: model.draft.releaseInfo)
        DisclosureGroup("更正资料", isExpanded: $opened) {
            EntryCredits(model: model, focus: focus, announced: announced)
            ForEach(fields) { field in
                ReleaseEditField(field: field, model: model).entryTransition()
            }
            if model.canFillRelease {
                Button("从 MusicBrainz 补全缺失发行资料") {
                    Task {
                        do { try await model.fillRelease() }
                        catch { if !Task.isCancelled { onError(error.localizedDescription) } }
                    }
                }
                .buttonStyle(.borderless)
                .disabled(model.busy)
                .entryTransition()
            }
        }
        .onAppear {
            if model.draft.title.whenFilled == nil || model.draft.artist.whenFilled == nil { opened = true }
        }
        .ledgerAnimation(value: opened)
        .ledgerAnimation(value: fields)
        .ledgerAnimation(value: model.canFillRelease)
    }
}

private struct ReleaseEditField: View {
    let field: EditableReleaseField
    let model: RecordEntryModel
    @State private var text: String
    @FocusState private var focused: Bool

    init(field: EditableReleaseField, model: RecordEntryModel) {
        self.field = field
        self.model = model
        _text = State(initialValue: field.value(in: model.draft.releaseInfo))
    }

    var body: some View {
        LabeledContent {
            TextField("选填", text: $text)
                .accessibilityLabel(field.title)
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
                .keyboardType(field == .discCount ? .numberPad : .default)
                .focused($focused)
                .onChange(of: text) { _, value in model.editRelease(field, value: value) }
                .onChange(of: field.value(in: model.draft.releaseInfo)) { _, value in
                    if !focused { text = value }
                }
        } label: { Text(field.title) }
    }
}
