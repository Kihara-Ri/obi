// 已绑定版本的可更正字段与同版补全，对照 web/src/forms/record/{ReleaseDetails,pickRelease}。
import ObiEntry
import SwiftUI

struct EntryReleaseEdits: View {
    let model: RecordEntryModel
    let focus: FocusState<EntryAnchor?>.Binding
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding
    @State private var error: String?

    var body: some View {
        let fields = EditableReleaseField.fields(for: model.draft.releaseInfo)
        VStack(alignment: .leading, spacing: 0) {
            // 新增时名称和艺人缺了才在「这一张」里补，这里只更正发行资料。
            if model.originalRecord != nil {
                EntryCredits(model: model, focus: focus, announced: announced).entryLine()
            }
            ForEach(fields) { field in
                ReleaseEditField(field: field, model: model).entryLine().entryTransition()
            }
            if model.originalRecord != nil && model.canFillRelease {
                Button("从 MusicBrainz 补全缺失发行资料") {
                    Task {
                        do { try await model.fillRelease() }
                        catch { if !Task.isCancelled { self.error = error.localizedDescription } }
                    }
                }
                .buttonStyle(.borderless).obiType(.filter).foregroundStyle(ObiInk.link)
                .disabled(model.busy).padding(.top, 10)
                .entryTransition()
            }
        }
        .alert("操作失败", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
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
        } label: { EntryRowLabel(title: field.title) }
    }
}

extension View {
    /// 框内自己排的一行，下面带细线。
    fileprivate func entryLine() -> some View {
        frame(minHeight: 42).overlay(alignment: .bottom) { Rectangle().fill(ObiInk.line).frame(height: 1) }
    }
}
