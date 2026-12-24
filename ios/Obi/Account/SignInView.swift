// 登录页：唱片标志与一张卡片，先填服务器再输动态码。对照 static/login.html 与 login.css。
import SwiftUI

struct SignInView: View {
    @State var flow: SignInFlow
    var cancel: (() -> Void)?
    /// 不连服务器，直接在这台手机上记账。
    var local: (() async throws -> Void)?

    var body: some View {
        GeometryReader { proxy in
            // 键盘弹出后可用高度变小，按网页的比例收紧唱片和留白。
            let squeeze = min(64, max(0, (440 - proxy.size.height) / 4))
            ScrollView {
                SignInCard(flow: flow, squeeze: squeeze, local: local)
                    .frame(maxWidth: 340).padding(.horizontal, 24).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .ledgerAnimation(value: squeeze)
        }
        .background(ObiInk.page.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            if let cancel {
                Button("取消", action: cancel).buttonStyle(ObiActionStyle(primary: false, quiet: true))
                    .padding(.leading, 12).disabled(flow.busy)
            }
        }
    }
}

private struct SignInCard: View {
    let flow: SignInFlow
    let squeeze: CGFloat
    let local: (() async throws -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            VinylDisc(spinning: flow.busy).frame(width: 104 - squeeze * 2, height: 104 - squeeze * 2)
                .padding(.bottom, 20 - squeeze / 2)
            Text("Obi").webSize(25, .bold).foregroundStyle(ObiInk.text).accessibilityAddTraits(.isHeader)
                .padding(.bottom, 22 - squeeze / 4)
            ZStack(alignment: .top) {
                if flow.step == .server {
                    SignInServerStep(flow: flow, local: local).entryTransition()
                } else {
                    SignInCodeStep(flow: flow).entryTransition()
                }
            }
        }
        .padding(.horizontal, 26).padding(.top, 32 - squeeze / 3).padding(.bottom, 24 - squeeze / 4)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 14).fill(ObiInk.panel)
                .shadow(color: ObiInk.shadowInk.opacity(0.55), radius: 14, y: 8)
        }
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(ObiInk.line) }
        .ledgerAnimation(value: flow.step)
        .ledgerAnimation(value: flow.problem)
        .ledgerAnimation(value: flow.busy)
    }
}

private struct SignInServerStep: View {
    @Bindable var flow: SignInFlow
    let local: (() async throws -> Void)?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("服务器地址").obiType(.filter).foregroundStyle(ObiInk.muted).padding(.horizontal, 2).padding(.bottom, 6)
            HStack(spacing: 6) {
                TextField("服务器地址", text: $flow.address, prompt: Text(verbatim: "obi.example.com").foregroundStyle(ObiInk.faint))
                    .keyboardType(.URL).textContentType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.continue).focused($focused)
                    .onSubmit(submit)
                if focused, !flow.address.isEmpty {
                    Button { flow.address = "" } label: {
                        Image(systemName: "xmark.circle.fill").obiType(.row).foregroundStyle(ObiInk.faint)
                            .frame(width: 32, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("清空地址").entryTransition()
                }
            }
            .obiType(.body).foregroundStyle(ObiInk.text)
            .padding(.leading, 12).padding(.trailing, 6).frame(minHeight: 46)
            .background(ObiInk.track, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(flow.problem != nil ? ObiInk.red : focused ? ObiInk.link : ObiInk.strongLine,
                                  lineWidth: focused ? 2 : 1)
            }
            .disabled(flow.busy)
            SignInProblemLine(text: flow.problem).padding(.top, flow.problem == nil ? 0 : 8)
            Button(action: submit) {
                Text(flow.busy ? "正在连接…" : flow.problem == nil ? "继续" : "重试").contentTransition(.opacity)
            }
            .buttonStyle(DrawerButton(primary: true)).disabled(!flow.canConnect).padding(.top, 14)
            if let local {
                Button("先不连服务器，在本机使用") { Task { await flow.start(local) } }
                    .buttonStyle(DrawerButton()).disabled(flow.busy).padding(.top, 10)
                Text("以后连上服务器，本机的账本会并过去。").obiType(.caption).foregroundStyle(ObiInk.muted)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.top, 8)
            }
        }
        .ledgerAnimation(value: focused)
        .ledgerAnimation(value: flow.address.isEmpty)
    }

    private func submit() { Task { await flow.checkServer() } }
}
