// 查询与条码扫描共用输入框，对照 LookupPage.tsx。
import ObiEntry
import SwiftUI

struct LookupControls: View {
    @Binding var input: String
    @Binding var medium: LookupMedium
    let focused: FocusState<Bool>.Binding
    let busy: Bool
    let scan, submit, openStore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    TextField("条码、编号或专辑名", text: $input,
                              prompt: Text("条码、编号或专辑名").foregroundColor(ObiInk.faint))
                        .obiType(.body).foregroundStyle(ObiInk.text)
                        .focused(focused).submitLabel(.search).autocorrectionDisabled()
                        .onSubmit { if !busy { submit() } }
                    if !input.isEmpty {
                        Button("清空", systemImage: "xmark.circle.fill") { input = "" }.entryTransition()
                    }
                    Button("扫描条码", systemImage: "barcode.viewfinder", action: scan).disabled(busy)
                }
                .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(ObiInk.muted)
                .padding(.horizontal, 12).frame(minHeight: 45).obiPanel(10)
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(focused.wrappedValue ? ObiInk.link : .clear) }
                .ledgerAnimation(value: input.isEmpty).ledgerAnimation(value: focused.wrappedValue)
                Button(action: submit) { Text(busy ? "查询中…" : "查询").contentTransition(.opacity) }
                    .buttonStyle(ObiActionStyle(primary: true)).disabled(busy)
            }
            HStack(spacing: 10) {
                Text("介质").obiType(.caption).foregroundStyle(ObiInk.muted)
                ObiSegments(values: LookupMedium.allCases, selection: $medium) { Text($0.label) }
                    .frame(maxWidth: 228).disabled(busy)
                Spacer(minLength: 0)
                Button("唱片店", systemImage: "barcode.viewfinder", action: openStore)
                    .buttonStyle(.plain).obiType(.control, .semibold).fixedSize().frame(minHeight: 44)
                    .foregroundStyle(ObiInk.link).disabled(busy)
            }
        }
        .ledgerAnimation(value: busy)
    }
}
