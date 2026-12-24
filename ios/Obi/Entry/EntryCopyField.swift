// 单行实物确认，对照 web/src/components/CopyField/CopyField.tsx。空的必选项默认展开，选填项自行收起。
import SwiftUI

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
        ObiFold(open: open) {
            LabeledContent {
                Text(value.whenFilled ?? (required ? "必选" : "选填"))
                    .foregroundStyle(!value.isEmpty ? ObiInk.muted : required ? ObiInk.warning : ObiInk.faint)
                    .fontWeight(value.isEmpty && required ? .semibold : .regular)
                    .multilineTextAlignment(.trailing).contentTransition(.opacity)
            } label: { EntryRowLabel(title: title, hint: hint) }
        } content: {
            VStack(alignment: .leading, spacing: 10, content: content)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
        }
        .frame(minHeight: 36)
        .onChange(of: value) { if required && expanded == nil { override = nil } }
        .ledgerAnimation(value: value)
        .ledgerAnimation(value: hint)
    }
}

/// 「这一张」每行的项目名，提示在下一行。
struct EntryRowLabel: View {
    let title: String
    var hint: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).obiType(.body, .medium).foregroundStyle(ObiInk.text)
            if let hint {
                Text(hint).obiType(.metadata).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
            }
        }
    }
}

/// 展开后的单选分段。再点已选的一项由调用方决定是否清空。
struct EntryChoice: View {
    let title: String
    let options: [(value: String, label: String)]
    let selection: String
    var enabled: (String) -> Bool = { _ in true }
    let pick: (String) -> Void

    var body: some View {
        ObiSegments(values: options.map(\.value), selection: Binding(get: { selection }, set: pick), height: 32,
                    enabled: enabled) { value in
            Text(options.first { $0.value == value }?.label ?? value).lineLimit(1).minimumScaleFactor(0.75)
        }
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}
