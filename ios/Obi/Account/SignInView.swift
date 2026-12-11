// 使用系统表单收集服务器根地址，授权网页由账户入口打开。
import SwiftUI

struct SignInView: View {
    let isSigning: Bool
    let signIn: (String) async -> Void

    @State private var address = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("服务器地址") {
                    TextField("服务器地址", text: $address, prompt: Text("https://obi.example.com"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .disabled(isSigning)
                        .onSubmit(submit)
                }
                Button(action: submit) {
                    HStack {
                        ZStack {
                            Image(systemName: "person.badge.key")
                                .opacity(isSigning ? 0 : 1)
                            if isSigning {
                                ProgressView()
                                    .controlSize(.small)
                                    .transition(.opacity)
                            }
                        }
                        .accessibilityHidden(true)
                        Text(isSigning ? "正在登录" : "登录")
                            .contentTransition(.opacity)
                    }
                }
                .disabled(!canSubmit)
                .ledgerAnimation(value: isSigning)
            }
            .navigationTitle("Obi")
        }
    }

    private var canSubmit: Bool {
        !isSigning && !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        guard canSubmit else { return }
        let submitted = address.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { await signIn(submitted) }
    }
}
