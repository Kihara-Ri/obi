// 包装预设沿用 ObiEntry；其他包装保存实物原文，不套用三维结构。
import ObiEntry
import SwiftUI

struct EntryPackaging: View {
    let model: RecordEntryModel
    let focus: FocusState<EntryAnchor?>.Binding
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding

    @State private var override: Bool?
    @State private var customText: String
    @State private var custom = false
    @Environment(\.dynamicTypeSize) private var size

    init(model: RecordEntryModel, focus: FocusState<EntryAnchor?>.Binding,
         announced: AccessibilityFocusState<EntryAnchor?>.Binding) {
        self.model = model
        self.focus = focus
        self.announced = announced
        _customText = State(initialValue: Self.unlistedText(model.physicalPackaging))
    }

    private var current: String { model.physicalPackaging }
    private var open: Binding<Bool> {
        Binding(get: { override ?? current.isEmpty }, set: { override = $0 })
    }

    private var options: [(key: String, label: String)] {
        if model.physicalMedium == .vinyl { return VINYL_PACKAGING.map { ($0.value, $0.label) } }
        return PACKAGING_PRESETS.map { ($0.value, $0.label) }
    }

    var body: some View {
        EntryCopyField(title: "实物包装", value: packagingDisplay(current).name, expanded: open) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: size.isAccessibilitySize ? 2 : 3), spacing: 8) {
                ForEach(options + [("other", "其他")], id: \.key) { option in
                    choice(option.key, option.key == "other" ? "其他" : PACKAGING_ZH[option.key] ?? option.label)
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel("包装")
            .focusable()
            .focused(focus, equals: .packaging)
            .accessibilityFocused(announced, equals: .packaging)
            if custom || packagingKind(current) == "other" {
                TextField("其他包装", text: $customText)
                    .accessibilityLabel("其他包装")
                    .entryInputFocus(focus, at: .customPackaging)
                    .onChange(of: customText) { _, raw in
                        guard custom || packagingKind(current) == "other" else { return }
                        let next = raw.whenFilled == nil ? "Other" : raw
                        if next != model.draft.version { model.setPackaging(label: next) }
                    }
                    .entryBox()
                    .entryTransition()
            }
        }
        .id(EntryAnchor.packaging)
        .onChange(of: identityOf(model.draft.releaseInfo)) { _, id in
            guard !id.isEmpty,
                  EntryTextPolicy.mayApplyExternalText(isFocused: focus.wrappedValue == .customPackaging) else { return }
            custom = false
            override = nil
            customText = Self.unlistedText(current)
        }
        .ledgerAnimation(value: current)
        .ledgerAnimation(value: custom)
    }

    private func choice(_ key: String, _ label: String) -> some View {
        let on = packagingKind(current) == key
        let shape = RoundedRectangle(cornerRadius: WebMetric.smallRadius)
        return Button { select(key) } label: {
            VStack(spacing: 5) {
                ObiIcon(.packaging(key), 28)
                Text(label).obiType(.metadata, on ? .semibold : .medium).lineLimit(2).multilineTextAlignment(.center)
            }
            .foregroundStyle(ObiInk.text).padding(.vertical, 9).padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(on ? ObiInk.yellow.opacity(0.18) : ObiInk.panel, in: shape)
            .overlay { shape.strokeBorder(on ? ObiInk.yellow : ObiInk.line, lineWidth: on ? 1.5 : 1) }
            .contentShape(shape)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func select(_ key: String) {
        if focus.wrappedValue == .customPackaging { focus.wrappedValue = nil }
        let previous = current
        ObiHaptics.selection(from: packagingKind(previous), to: key)
        custom = key == "other"
        if custom {
            override = true
            if packagingKind(previous) != key { model.setPackaging(label: "Other") }
            customText = Self.unlistedText(previous)
        } else if let selected = options.first(where: { $0.key == key }) {
            model.setPackaging(label: selected.label)
            override = nil
            customText = ""
        }
    }

    private static func unlistedText(_ packaging: String) -> String {
        packagingKind(packaging) == "other" && packaging != "Other" ? packaging : ""
    }
}
