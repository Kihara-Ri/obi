// 账本地址、动态码和设备授权都在同一原生表单中完成。
import ObiNetwork
import SwiftUI

struct SignInView: View {
    let isSigning: Bool
    let signIn: (String, String, Bool) async -> Void
    var account: URL?
    var cancel: (() -> Void)?

    @State private var address = ""
    @State private var code = ""
    @State private var remember = true
    @FocusState private var enteringCode: Bool
    private var target: String { account?.absoluteString ?? address.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ObiForm {
                Section(title: "服务器地址") {
                    if let account {
                        Text(account.absoluteString)
                    } else {
                        TextField("服务器地址", text: $address, prompt: Text("obi.example.com"))
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.next)
                            .onSubmit { enteringCode = true }
                            .onChange(of: address) { code = "" }
                    }
                }
                Section {
                    SecureField("6 位动态码", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .focused($enteringCode)
                        .onChange(of: code) {
                            code = String(code.filter { $0.isASCII && $0.isNumber }.prefix(6))
                        }
                        .onSubmit(submit)
                } header: {
                    ObiSectionTitle(text: "身份验证")
                } footer: {
                    Text("请输入验证器中这个账本的动态码。")
                }
                Section {
                    Toggle("允许至撤销", isOn: $remember)
                } header: {
                    ObiSectionTitle(text: "设备授权")
                } footer: {
                    Text(remember ? "允许这台 iPhone 查看和修改全部账本数据，直至撤销授权。" :
                            "仅本次允许这台 iPhone 查看和修改全部账本数据。")
                        .contentTransition(.opacity)
                }
                Button(action: submit) {
                    HStack {
                        if isSigning { ProgressView().controlSize(.small).entryTransition() }
                        Text(isSigning ? "正在登录…" : "登录并授权").contentTransition(.opacity)
                    }
                }
                .buttonStyle(DrawerButton(primary: true))
                .disabled(!canSubmit)
                .listRowInsets(EdgeInsets())
            }
            .disabled(isSigning)
            .scrollDismissesKeyboard(.interactively)
            .ledgerAnimation(value: isSigning)
            .ledgerAnimation(value: remember)
            .navigationTitle(account != nil ? "重新登录" : "登录账本")
            .toolbar {
                if let cancel {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消", action: cancel).disabled(isSigning)
                    }
                }
            }
        }
    }

    private var canSubmit: Bool { !isSigning && !target.isEmpty && code.count == 6 }

    private func submit() {
        guard canSubmit else { return }
        let submitted = (target, code, remember)
        code = ""
        enteringCode = false
        Task { await signIn(submitted.0, submitted.1, submitted.2) }
    }
}
