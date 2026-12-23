// 「这一张」的实物字段，对照 web/src/forms/record/CopyCard.tsx。
import ObiEntry
import SwiftUI

struct EntryCopySection: View {
    let model: RecordEntryModel
    let focus: FocusState<EntryAnchor?>.Binding
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding

    var body: some View {
        Section(title: "这一张") {
            if let kind = model.entryKind { entryKind(kind).entryTransition() }
            if showMedium { medium.entryTransition() }
            if showCredits { EntryCredits(model: model, focus: focus, announced: announced).entryTransition() }
            if showRegion { region.entryTransition() }
            EntryPackaging(model: model, focus: focus, announced: announced)
            if model.physicalMedium == .vinyl {
                let spec = model.draft.vinyl
                let size = vinylSize(spec, model.draft.releaseInfo)
                let speed = VINYL_SPEEDS.first { $0.value == spec?["speed"]?.stringValue }?.label ?? ""
                let value = [size.isEmpty ? "" : size + "″", speed, spec?["mediaGrade"]?.stringValue ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                EntryCopyField(title: "黑胶规格与品相", hint: "尺寸、转速、彩胶、品相", value: value, required: false) {
                    EntryVinylFields(model: model, focus: focus)
                }
                .entryTransition()
            }
            obi
            if model.entryKind != nil || model.originalRecord != nil {
                EntryCopyField(title: "版本说明", value: model.edition, required: false) {
                    EntryEditionPicker(model: model, focus: focus)
                }
                .entryTransition()
            }
        }
        .ledgerAnimation(value: model.entryKind)
        .ledgerAnimation(value: showMedium)
        .ledgerAnimation(value: showCredits)
        .ledgerAnimation(value: showRegion)
        .ledgerAnimation(value: model.physicalMedium)
    }

    private var showCredits: Bool {
        if model.originalRecord != nil { return boundSource(model.draft.releaseInfo) == nil }
        return model.showCredits || focus.wrappedValue == .title || focus.wrappedValue == .artist
    }

    private var showMedium: Bool { model.showMedium || model.originalRecord != nil }
    private var showRegion: Bool { model.showRegion || model.originalRecord != nil }

    private func entryKind(_ kind: EntryKind) -> some View {
        EntryCopyField(title: "发行版类型", hint: kind.hint, value: kind.label) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(EntryKind.allCases, id: \.self) { option in
                    entryChoice(option.label, selected: kind == option) { model.setEntryKind(option) }
                        .disabled(model.lockPending && option != .pending)
                }
            }
            .accessibilityLabel("发行版类型")
        }
    }

    private var medium: some View {
        EntryCopyField(title: "介质", hint: model.entryKind == nil ? "资料库没写这一版的介质，按实物选" : nil,
                       value: model.physicalMedium?.label ?? "") {
            ViewThatFits(in: .horizontal) {
                HStack { mediumChoices }.fixedSize()
                VStack(alignment: .leading) { mediumChoices }
            }
            .accessibilityLabel("实物介质")
        }
        .focusable()
        .focused(focus, equals: .medium)
        .accessibilityFocused(announced, equals: .medium)
        .id(EntryAnchor.medium)
    }

    private var mediumChoices: some View {
        ForEach(ObiEntry.Medium.allCases, id: \.self) { value in
            entryChoice(value.label, selected: model.physicalMedium == value) { model.chooseMedium(value) }
        }
    }

    private var region: some View {
        VStack(alignment: .leading) {
            Picker("地区", selection: Binding(
                get: { regionCode(model.draft.releaseInfo["countryOverride"]?.stringValue) == "XU"
                    ? "" : regionCode(model.draft.releaseInfo["countryOverride"]?.stringValue) },
                set: model.setRegion
            )) {
                Text(model.originalRecord != nil ? "沿用资料库" : "请选择").tag("")
                    .disabled(model.originalRecord == nil)
                ForEach(REGION_CHOICES, id: \.value) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.navigationLink)
            .focusable()
            .focused(focus, equals: .region)
            .accessibilityFocused(announced, equals: .region)
            Text("看外壳背面或侧标上的发行商 / 价格").obiType(.control).foregroundStyle(.secondary)
        }
        .id(EntryAnchor.region)
    }

    private var obi: some View {
        EntryCopyField(title: "侧标（OBI）",
                       hint: model.requiresExplicitObi ? "日版必选" : "外版一般没有，有就改「带侧标」",
                       value: model.effectiveObi) {
            ViewThatFits(in: .horizontal) {
                HStack { obiChoices }.fixedSize()
                VStack(alignment: .leading) { obiChoices }
            }
            .accessibilityLabel("侧标状态")
        }
        .focusable()
        .focused(focus, equals: .obi)
        .accessibilityFocused(announced, equals: .obi)
        .id(EntryAnchor.obi)
    }

    private var obiChoices: some View {
        ForEach(["带侧标", "无侧标"], id: \.self) { value in
            entryChoice(value, selected: model.effectiveObi == value) { model.setObi(value) }
        }
    }

    private func entryChoice(_ title: String, selected: Bool, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            if selected { Label(title, systemImage: "checkmark") }
            else { Text(title) }
        }
        .buttonStyle(.bordered)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
