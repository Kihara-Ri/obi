// 页面里的一条提示：普通说明是灰字，提醒和出错带浅黄底，可附「重试」。
// 对照 web/src/styles/artists.css 的 .profile-note、.profile-banner。
import SwiftUI

struct ObiBanner: View {
    enum Tone { case note, busy, warning, error }

    let text: String
    var tone = Tone.note
    var button = "重试"
    var action: (() -> Void)?

    init(_ text: String, tone: Tone = .note, button: String = "重试", action: (() -> Void)? = nil) {
        self.text = text
        self.tone = tone
        self.button = button
        self.action = action
    }

    var body: some View {
        let boxed = tone == .warning || tone == .error
        HStack(spacing: 8) {
            if tone == .busy { ProgressView().controlSize(.small).accessibilityHidden(true).entryTransition() }
            if boxed { Image(systemName: "exclamationmark.circle").accessibilityHidden(true).entryTransition() }
            Text(text).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                Button(button, action: action).buttonStyle(.plain).fontWeight(.semibold)
                    .foregroundStyle(ObiInk.text).frame(minWidth: 44, minHeight: 32).entryTransition()
            }
        }
        .obiType(.control).foregroundStyle(ink)
        .padding(boxed ? 12 : 0)
        .background(boxed ? ObiInk.wash : .clear, in: .rect(cornerRadius: WebMetric.smallRadius))
        .accessibilityElement(children: action == nil ? .combine : .contain)
        .ledgerAnimation(value: tone).ledgerAnimation(value: text)
    }

    private var ink: Color {
        switch tone {
        case .note, .busy: ObiInk.muted
        case .warning: ObiInk.warning
        case .error: ObiInk.red
        }
    }
}
