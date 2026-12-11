// 把滚动后的焦点请求交给已经挂载的输入控件。
import SwiftUI

@MainActor
final class EntryInputFocus {
    let id: UUID
    let anchor: EntryAnchor
    private var handled = false

    init(id: UUID, anchor: EntryAnchor) {
        self.id = id
        self.anchor = anchor
    }

    func fulfill(_ action: () -> Bool) {
        guard !handled else { return }
        handled = action()
    }
}

extension EnvironmentValues {
    @Entry var entryInputFocus: EntryInputFocus? = nil
}

extension View {
    func entryInputFocus(_ focus: FocusState<EntryAnchor?>.Binding, at anchor: EntryAnchor) -> some View {
        modifier(EntryInputFocusModifier(focus: focus, anchor: anchor))
    }
}

private struct EntryInputFocusModifier: ViewModifier {
    let focus: FocusState<EntryAnchor?>.Binding
    let anchor: EntryAnchor
    @Environment(\.entryInputFocus) private var request

    func body(content: Content) -> some View {
        content.focused(focus, equals: anchor)
            .task(id: request?.anchor == anchor ? request?.id : nil) {
                guard let request, request.anchor == anchor else { return }
                // Form 延迟挂载滚入视口的行。先注册实际 TextField，再设置 FocusState。
                await Task.yield()
                guard !Task.isCancelled else { return }
                request.fulfill {
                    focus.wrappedValue = anchor
                    return true
                }
            }
    }
}

