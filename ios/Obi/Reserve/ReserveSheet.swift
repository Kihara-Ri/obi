// 委托各表单的底部面板，提交、删除和取消关联共用同一份排队状态，对照 web/src/forms/ReservationForms.tsx 的 useReserveSubmit。
import SwiftUI
import UIKit

typealias ReservePerform = (@escaping () async throws -> Void) -> Void

struct ReserveSheet<Fields: View, Extra: View>: View {
    let title: String
    let submitTitle: String?
    let canSubmit: Bool
    var closeTitle = "取消"
    var edited = false
    /// 短表单给出占屏比例，空值用全高。
    var height: CGFloat?
    let submit: () async throws -> Void
    /// 排在取消左边的操作，执行时交给 perform，成功后面板收起。
    @ViewBuilder let extra: (@escaping ReservePerform) -> Extra
    @ViewBuilder let fields: () -> Fields

    @State private var saving = false
    @State private var leaving = false
    @State private var error: String?

    var body: some View {
        ObiPanelForm(title: title, submitTitle: submitTitle, closeTitle: closeTitle, canSubmit: canSubmit,
                     edited: edited, busy: saving, message: error, leaving: $leaving,
                     submit: { perform(submit) }, extra: { extra(perform) }, fields: fields)
            .obiEditPanel(height: height)
            .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
    }

    private func perform(_ work: @escaping () async throws -> Void) {
        guard !saving else { return }
        saving = true
        error = nil
        Task {
            do {
                try await work()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                leaving = true
            } catch {
                self.error = error.localizedDescription
                saving = false
            }
        }
    }
}

extension ReserveSheet where Extra == EmptyView {
    init(title: String, submitTitle: String?, canSubmit: Bool, edited: Bool = false, height: CGFloat? = nil,
         submit: @escaping () async throws -> Void, @ViewBuilder fields: @escaping () -> Fields) {
        self.init(title: title, submitTitle: submitTitle, canSubmit: canSubmit, edited: edited, height: height,
                  submit: submit, extra: { _ in EmptyView() }, fields: fields)
    }
}

/// 底栏里的删除按钮，先说清会删掉什么再执行。
struct ReserveDeleteButton: View {
    let message: String
    let action: () -> Void
    @State private var asking = false

    var body: some View {
        Button("删除", role: .destructive) { asking = true }
            .confirmationDialog(message, isPresented: $asking, titleVisibility: .visible) {
                Button("删除", role: .destructive, action: action)
                Button("取消", role: .cancel) {}
            }
    }
}
