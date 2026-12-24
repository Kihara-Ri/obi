// 点进金额框时全选已有数字，直接输入就覆盖。已在编辑时再点一下，照常移动光标改其中一位。
// 只给金额和比例这类短数字用，标题、备注等文字框不要用，否则误触会冲掉整段。
import SwiftUI
import UIKit

private struct OverwriteOnFocus: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .onChange(of: focused) { _, now in
                guard now else { return }
                // 点按会在获得焦点之后再放光标，等这一轮事件结束再全选，否则选区会被冲掉。
                DispatchQueue.main.async {
                    guard focused else { return }
                    UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
                }
            }
    }
}

extension View {
    func overwriteOnFocus() -> some View { modifier(OverwriteOnFocus()) }
}
