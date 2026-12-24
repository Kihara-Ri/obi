// 查询控件直接编辑本地原文，查找规则由外层表单同步给模型。
import SwiftUI
import UIKit

struct EntryLookupField: View {
    @Binding var text: String
    let editor: EntryLookupEditor
    let placeholder: String
    let checking: Bool
    let focus: FocusState<EntryAnchor?>.Binding
    let announced: AccessibilityFocusState<EntryAnchor?>.Binding
    let submit: () -> Void
    let scan: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            HStack {
                // 从规范化模型反读 Binding 会覆盖 marked text 和选区，拼音上屏时就可能吞字或重复。
                TextField(placeholder, text: $text)
                    .accessibilityLabel("发行版")
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .entryInputFocus(focus, at: .lookup)
                    .accessibilityFocused(announced, equals: .lookup)
                    .onSubmit(submit)
                    .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidChangeNotification)) { event in
                        guard focus.wrappedValue == .lookup, let field = event.object as? UITextField,
                              field.isFirstResponder else { return }
                        editor.field = field
                    }
                Button(action: scan) {
                    Label("扫描条码", systemImage: "barcode.viewfinder").labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
            }
            .entryBox(onPanel: true)
            Button("查询", action: submit)
                .buttonStyle(DrawerButton(primary: true))
                .frame(width: typeSize.isAccessibilitySize ? nil : 64)
                .disabled(checking)
        }
    }
}

@MainActor
final class EntryLookupEditor {
    weak var field: UITextField?

    var isComposing: Bool { field?.isFirstResponder == true && field?.markedTextRange != nil }
}

extension View {
    /// 单独成框的输入框，对照网页抽屉的 input 外观。卡片里用白底，直接在面板上用灰底。
    func entryBox(onPanel: Bool = false) -> some View {
        obiType(.input).foregroundStyle(ObiInk.text)
            .padding(.horizontal, 11).frame(minHeight: 40)
            .background(onPanel ? ObiInk.track : ObiInk.panel, in: .rect(cornerRadius: WebMetric.smallRadius))
            .overlay { RoundedRectangle(cornerRadius: WebMetric.smallRadius).strokeBorder(ObiInk.line) }
    }
}
