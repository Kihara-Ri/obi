// 单行实物确认，展开缺项并保留选填项编辑状态。
import SwiftUI

/// 实物确认行，空的必选项默认展开，选填项自行收起。
struct EntryCopyField<Content: View>: View {
    let title: String
    var hint: String? = nil
    let value: String
    var required = true
    var expanded: Binding<Bool>? = nil
    @ViewBuilder let content: () -> Content

    @State private var override: Bool?

    private var open: Binding<Bool> {
        expanded ?? Binding(get: { override ?? (required && value.isEmpty) }, set: { override = $0 })
    }

    var body: some View {
        DisclosureGroup(isExpanded: open) {
            if open.wrappedValue {
                VStack(alignment: .leading, spacing: 8, content: content)
                    .padding(.vertical, 4)
                    .entryTransition()
            }
        } label: {
            LabeledContent {
                Text(value.whenFilled ?? (required ? "必选" : "选填"))
                    .contentTransition(.opacity)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                    if let hint {
                        Text(hint).obiType(.control).foregroundStyle(.secondary)
                            .contentTransition(.opacity)
                    }
                }
            }
        }
        .onChange(of: value) { if required && expanded == nil { override = nil } }
        .ledgerAnimation(value: open.wrappedValue)
        .ledgerAnimation(value: value)
        .ledgerAnimation(value: hint)
    }
}
