// 「这一张」按网页顺序确认这份实物，复用 ObiEntry 的缺项和预设。
import ObiEntry
import SwiftUI

struct EntryCopySection: View {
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
        Section("这一张") {
            if let kind = model.entryKind { entryKind(kind).entryTransition() }
            if model.showMedium { medium.entryTransition() }
            if showCredits {
                credit("专辑名", text: $title, anchor: .title)
                    .onChange(of: title) { _, value in
                        if value != model.draft.title { model.setTitle(value) }
                    }
                    .entryTransition()
                credit("艺人", text: $artist, anchor: .artist)
                    .onChange(of: artist) { _, value in
                        if value != model.draft.artist { model.setArtist(value) }
                    }
                    .entryTransition()
            }
            if model.showRegion { region.entryTransition() }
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
            if model.entryKind != nil {
                EntryCopyField(title: "版本说明", value: model.edition, required: false) {
                    EntryEditionPicker(model: model, focus: focus)
                }
                .entryTransition()
            }
        }
        .onChange(of: identityOf(model.draft.releaseInfo)) { _, identity in
            guard !identity.isEmpty else { return }
            if EntryTextPolicy.mayApplyExternalText(isFocused: focus.wrappedValue == .title) {
                title = model.draft.title
            }
            if EntryTextPolicy.mayApplyExternalText(isFocused: focus.wrappedValue == .artist) {
                artist = model.draft.artist
            }
        }
        .ledgerAnimation(value: model.entryKind)
        .ledgerAnimation(value: model.showMedium)
        .ledgerAnimation(value: showCredits)
        .ledgerAnimation(value: model.showRegion)
        .ledgerAnimation(value: model.physicalMedium)
    }

    private var showCredits: Bool {
        // 已绑定版本只补缺字段时，也要等到用户离开输入框才收起。
        model.showCredits || focus.wrappedValue == .title || focus.wrappedValue == .artist
    }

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

    private func credit(_ label: String, text: Binding<String>, anchor: EntryAnchor) -> some View {
        LabeledContent {
            TextField("必填", text: text)
                .accessibilityLabel(label)
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
                .entryInputFocus(focus, at: anchor)
                .accessibilityFocused(announced, equals: anchor)
        } label: { Text(label) }
        .id(anchor)
    }

    private var region: some View {
        VStack(alignment: .leading) {
            Picker("地区", selection: Binding(
                get: { regionCode(model.draft.releaseInfo["countryOverride"]?.stringValue) == "XU"
                    ? "" : regionCode(model.draft.releaseInfo["countryOverride"]?.stringValue) },
                set: model.setRegion
            )) {
                Text("请选择").tag("").disabled(true)
                ForEach(REGION_CHOICES, id: \.value) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.navigationLink)
            .focusable()
            .focused(focus, equals: .region)
            .accessibilityFocused(announced, equals: .region)
            Text("看外壳背面或侧标上的发行商 / 价格").font(.footnote).foregroundStyle(.secondary)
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
