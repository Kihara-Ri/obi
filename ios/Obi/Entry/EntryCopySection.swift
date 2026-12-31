// 「这一张」的实物字段，对照 web/src/forms/record/CopyCard.tsx。
import ObiEntry
import SwiftUI

struct EntryCopySection: View {
    let model: RecordEntryModel
    let focus: FocusState<EntryAnchor?>.Binding
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding

    var body: some View {
        Section(formTitle: "这一张") {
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
            EntryChoice(title: "发行版类型", options: EntryKind.allCases.map { ($0.rawValue, $0.label) }, selection: kind.rawValue,
                        enabled: { !model.lockPending || $0 == EntryKind.pending.rawValue }) { value in
                if let next = EntryKind(rawValue: value) { model.setEntryKind(next) }
            }
        }
    }

    private var medium: some View {
        EntryCopyField(title: "介质", hint: model.entryKind == nil ? "资料库没写这一版的介质，按实物选" : nil,
                       value: model.physicalMedium?.label ?? "") {
            EntryChoice(title: "实物介质", options: ObiEntry.Medium.allCases.map { ($0.rawValue, $0.label) },
                        selection: model.physicalMedium?.rawValue ?? "") { value in
                if let next = ObiEntry.Medium(rawValue: value) { model.chooseMedium(next) }
            }
        }
        .focusable()
        .focused(focus, equals: .medium)
        .accessibilityFocused(announced, equals: .medium)
        .id(EntryAnchor.medium)
    }

    private var region: some View {
        LabeledContent {
            Picker("地区", selection: Binding(
                get: { regionCode(model.draft.releaseInfo["countryOverride"]?.stringValue) == "XU"
                    ? "" : regionCode(model.draft.releaseInfo["countryOverride"]?.stringValue) },
                set: model.setRegion
            )) {
                Text(model.originalRecord != nil ? "沿用资料库" : "请选择").tag("")
                    .disabled(model.originalRecord == nil)
                ForEach(REGION_CHOICES, id: \.value) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.menu).labelsHidden().tint(ObiInk.muted).obiCompactPicker()
        } label: { EntryRowLabel(title: "地区", hint: "看外壳背面或侧标上的发行商 / 价格") }
        .focusable()
        .focused(focus, equals: .region)
        .accessibilityFocused(announced, equals: .region)
        .id(EntryAnchor.region)
    }

    private var obi: some View {
        EntryCopyField(title: "侧标（OBI）",
                       hint: model.requiresExplicitObi ? "日本发行必选" : "其他地区如有侧标，选「带侧标」",
                       value: model.effectiveObi) {
            EntryChoice(title: "侧标状态", options: (model.requiresExplicitObi ? ["带侧标", "无侧标", "原无侧标"] : ["带侧标", "无侧标"]).map { ($0, $0) },
                        selection: model.effectiveObi, pick: model.setObi)
        }
        .focusable()
        .focused(focus, equals: .obi)
        .accessibilityFocused(announced, equals: .obi)
        .id(EntryAnchor.obi)
    }
}
