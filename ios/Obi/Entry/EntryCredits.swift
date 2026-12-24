// 录入和编辑共用专辑名、艺人字段，对照 web/src/forms/record/ReleaseDetails.tsx。
import ObiEntry
import SwiftUI

struct EntryCredits: View {
    let model: RecordEntryModel
    let focus: FocusState<EntryAnchor?>.Binding
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding

    @State private var title: String
    @State private var artist: String

    init(model: RecordEntryModel, focus: FocusState<EntryAnchor?>.Binding,
         announced: AccessibilityFocusState<EntryAnchor?>.Binding) {
        self.model = model
        self.focus = focus
        self.announced = announced
        _title = State(initialValue: model.draft.title)
        _artist = State(initialValue: model.draft.artist)
    }

    var body: some View {
        Group {
            credit("专辑名", text: $title, anchor: .title)
                .onChange(of: title) { _, value in if value != model.draft.title { model.setTitle(value) } }
            credit("艺人", text: $artist, anchor: .artist)
                .onChange(of: artist) { _, value in if value != model.draft.artist { model.setArtist(value) } }
        }
        .onChange(of: identityOf(model.draft.releaseInfo)) { _, identity in
            guard !identity.isEmpty else { return }
            if EntryTextPolicy.mayApplyExternalText(isFocused: focus.wrappedValue == .title) { title = model.draft.title }
            if EntryTextPolicy.mayApplyExternalText(isFocused: focus.wrappedValue == .artist) { artist = model.draft.artist }
        }
    }

    private func credit(_ label: String, text: Binding<String>, anchor: EntryAnchor) -> some View {
        LabeledContent {
            TextField("必填", text: text)
                .accessibilityLabel(label)
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
                .entryInputFocus(focus, at: anchor)
                .accessibilityFocused(announced, equals: anchor)
        } label: { EntryRowLabel(title: label) }
        .id(anchor)
        .entryTransition()
    }
}
