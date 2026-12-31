// 编辑和交易面板共用的骨架：标题在上，内容是行组卡片，错误提示、取消和主按钮固定在底部。见 D-071。
// 对照 web/src/components/ui/Drawer.css 的 .drawer-body、.drawer-footer 与 forms/form-feedback.tsx。
// 外层配 obiEditPanel 或 obiEditSheet。需要先确认的次要操作（删除、取消关联）放 extra，排在取消左边。
import SwiftUI

struct ObiPanelForm<Fields: View, Extra: View>: View {
    let title: String
    /// 空值表示只读，底部只留关闭。
    let submitTitle: String?
    var closeTitle = "取消"
    var canSubmit = true
    /// 有改动时点取消或往下拉都先确认。
    var edited = false
    var busy = false
    var message: String?
    /// 保存成功后置为 true，面板自己收起。
    @Binding var leaving: Bool
    let submit: () -> Void
    @ViewBuilder let extra: () -> Extra
    @ViewBuilder let fields: () -> Fields

    @Environment(\.dismiss) private var dismiss
    @State private var discard = false

    var body: some View {
        ObiList { fields().obiFormRows() }.obiFormCard()
            .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .disabled(busy)
            .ledgerAnimation(value: message)
            .ledgerAnimation(value: submitTitle)
            .sheetGuard((busy || edited) && !leaving, ask: busy ? nil : { discard = true })
            // 收起动画中途碰到面板会被弹回，没离开就继续收起，见 CopyEditView。
            .task(id: leaving) {
                while leaving, !Task.isCancelled {
                    dismiss()
                    try? await Task.sleep(for: .milliseconds(700))
                }
            }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            if let message {
                Label(message, systemImage: "exclamationmark.circle")
                    .contentTransition(.opacity).entryTransition()
                    .accessibilityAddTraits(.updatesFrequently)
                    .obiType(.control).foregroundStyle(ObiInk.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.top, 10)
            }
            DrawerBar {
                extra()
                Button(closeTitle) { if edited { discard = true } else { leaving = true } }
                    .confirmationDialog("放弃未保存的修改？", isPresented: $discard, titleVisibility: .visible) {
                        Button("放弃修改", role: .destructive) { ObiHaptics.press(); leaving = true }
                        Button("继续编辑", role: .cancel) {}
                    }
                if let submitTitle {
                    Button(submitTitle, action: submit)
                        .contentTransition(.opacity)
                        .disabled(!canSubmit)
                        .buttonStyle(DrawerButton(primary: true))
                }
            }
            .disabled(busy)
        }
        .background(ObiInk.panel).ledgerAnimation(value: message)
    }
}

extension ObiPanelForm where Extra == EmptyView {
    init(title: String, submitTitle: String?, closeTitle: String = "取消", canSubmit: Bool = true, edited: Bool = false,
         busy: Bool = false, message: String? = nil, leaving: Binding<Bool>, submit: @escaping () -> Void,
         @ViewBuilder fields: @escaping () -> Fields) {
        self.init(title: title, submitTitle: submitTitle, closeTitle: closeTitle, canSubmit: canSubmit, edited: edited,
                  busy: busy, message: message, leaving: leaving, submit: submit, extra: { EmptyView() }, fields: fields)
    }
}
