// 金额输入保留本地原文，只把通过校验的值交给草稿。
import SwiftUI
import ObiCore

struct EntryAmountRow: View {
    let title: String
    let anchor: EntryAnchor
    let placeholder: String
    let direct: Binding<Currency>?
    let integer: Bool
    let modelValue: String
    let onEdit: (String) -> Void
    let focus: FocusState<EntryAnchor?>.Binding
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding

    @State private var input: String
    @State private var acceptedInput: String

    init(title: String, anchor: EntryAnchor, placeholder: String, integer: Bool, modelValue: String,
         onEdit: @escaping (String) -> Void, focus: FocusState<EntryAnchor?>.Binding,
         announced: AccessibilityFocusState<EntryAnchor?>.Binding, direct: Binding<Currency>?) {
        self.title = title
        self.anchor = anchor
        self.placeholder = placeholder
        self.direct = direct
        self.integer = integer
        self.modelValue = modelValue
        self.onEdit = onEdit
        self.focus = focus
        self.announced = announced
        _input = State(initialValue: modelValue)
        _acceptedInput = State(initialValue: modelValue)
    }

    var body: some View {
        LabeledContent {
            ExchangeAmount(title: title, value: $input, target: integer ? .jpy : .cny,
                           direct: direct, placeholder: placeholder)
                .entryInputFocus(focus, at: anchor)
                .accessibilityFocused(announced, equals: anchor)
        } label: { Text(title) }
        .onChange(of: input) { _, raw in
            guard let value = EntryAmount.modelText(raw, integer: integer) else { return }
            acceptedInput = raw
            if value != modelValue { onEdit(value) }
        }
        .onChange(of: focus.wrappedValue) { previous, next in
            // 保留焦点内的原文和选区，非法编辑离开输入框时恢复上次接受的原文。
            if previous == anchor && next != anchor && EntryAmount.modelText(input, integer: integer) == nil {
                input = acceptedInput
            }
        }
        .onChange(of: integer) { _, whole in
            // 用户切换到日元时，币种选择已结束金额编辑。
            guard whole, EntryTextPolicy.mayApplyExternalText(isFocused: focus.wrappedValue == anchor) else { return }
            acceptedInput = modelValue
            input = modelValue
        }
    }
}
