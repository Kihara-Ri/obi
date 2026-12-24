// 动态码输入：六个格子只负责显示，键盘、粘贴和系统填码共用一个透明输入框。登录页与重新登录面板共用。
import SwiftUI

struct SignInCodeStep: View {
    let flow: SignInFlow
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !flow.locked, let origin = flow.origin { server(SignInFlow.label(origin)).padding(.bottom, 16) }
            Text("Google Authenticator · 6 位动态码").obiType(.filter).foregroundStyle(ObiInk.muted)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 2).padding(.bottom, 6)
                .accessibilityHidden(true)
            ZStack {
                SignInSlots(value: flow.shown, active: focused && !flow.busy, invalid: !flow.rejected.isEmpty, busy: flow.busy)
                TextField("6 位动态码", text: $text, prompt: Text(verbatim: ""))
                    .keyboardType(.numberPad).textContentType(.oneTimeCode)
                    .focused($focused).foregroundStyle(.clear).tint(.clear)
                    .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                    .accessibilityValue(flow.shown)
            }
            SignInProblemLine(text: flow.problem).padding(.top, flow.problem == nil ? 0 : 10)
            action.frame(minHeight: 42).padding(.top, 10)
            if !flow.locked {
                Text("登录后，这台 iPhone 可查看和修改全部账本").obiType(.metadata).foregroundStyle(ObiInk.muted)
                    .multilineTextAlignment(.center).padding(.top, 10)
            }
        }
        .onAppear { focused = true }
        .onChange(of: text) { Task { await enter(text) } }
        .onChange(of: flow.busy) { if !flow.busy { text = flow.code } }
    }

    @ViewBuilder private var action: some View {
        ZStack {
            if flow.busy {
                Text("正在登录…").obiType(.control).foregroundStyle(ObiInk.muted).entryTransition()
            } else if flow.canRetry {
                Button("重试") { Task { await flow.verify() } }
                    .buttonStyle(ObiActionStyle(primary: true)).entryTransition()
            } else {
                PasteKey { value in Task { await enter(value) } }.entryTransition()
            }
        }
        .ledgerAnimation(value: flow.busy)
        .ledgerAnimation(value: flow.canRetry)
    }

    private func server(_ name: String) -> some View {
        Button(action: flow.changeServer) {
            HStack(spacing: 6) {
                Text(name).obiType(.caption, .medium).foregroundStyle(ObiInk.text).lineLimit(1).truncationMode(.middle)
                Text("更换").obiType(.caption).foregroundStyle(ObiInk.link)
            }
            .padding(.horizontal, 12).frame(minHeight: 30)
            .background(ObiInk.track, in: Capsule()).overlay { Capsule().strokeBorder(ObiInk.line) }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(flow.busy)
        .accessibilityLabel("服务器 " + name).accessibilityHint("更换服务器")
        .padding(.vertical, -6)
    }

    private func enter(_ value: String) async {
        let clean = SignInFlow.digits(value)
        await flow.enter(clean)
        if text != flow.code { text = flow.code }
    }
}

private struct SignInSlots: View {
    let value: String
    let active: Bool
    let invalid: Bool
    let busy: Bool

    var body: some View {
        let digits = Array(value)
        HStack(spacing: 6) {
            ForEach(0..<6, id: \.self) { index in
                let current = active && index == (invalid ? 0 : min(digits.count, 5))
                ZStack {
                    if index < digits.count {
                        Text(String(digits[index])).webSize(24, .semibold).fontDesign(.monospaced)
                            .foregroundStyle(invalid ? ObiInk.red : ObiInk.text).id(digits[index]).entryTransition()
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(busy ? ObiInk.surface3 : ObiInk.track, in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(invalid ? ObiInk.red : current ? ObiInk.link : ObiInk.strongLine, lineWidth: current ? 2 : 1)
                }
            }
        }
        .animation(LedgerMotion.fade, value: value)
        .animation(LedgerMotion.fade, value: active)
        .animation(LedgerMotion.fade, value: invalid)
        .animation(LedgerMotion.fade, value: busy)
        .accessibilityHidden(true)
    }
}

/// 错误就近显示并朗读，没有错误时不占位置。
struct SignInProblemLine: View {
    let text: String?

    var body: some View {
        ZStack {
            if let text {
                Label(text, systemImage: "exclamationmark.circle").obiType(.filter).foregroundStyle(ObiInk.red)
                    .labelIconToTitleSpacing(5).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true).entryTransition()
            }
        }
        .onChange(of: text) { if let text { AccessibilityNotification.Announcement(text).post() } }
    }
}
