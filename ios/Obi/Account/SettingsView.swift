// 显示账户、待处理入口及退出确认，写队列仍由 LedgerModel 管理。
import ObiSync
import SwiftUI

struct SettingsView: View {
    let model: LedgerModel
    let signOut: () async -> Void

    @State private var confirmSignOut = false

    var body: some View {
        List {
            if let account = model.account {
                Section("账户") {
                    LabeledContent("服务器地址", value: account.origin.absoluteString)
                    LabeledContent("登录时间", value: account.signedInAt.formatted(date: .numeric, time: .shortened))
                }
            }
            NavigationLink {
                PendingOperationsView(model: model)
            } label: {
                LabeledContent {
                    Text(model.pending.count, format: .number)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                } label: {
                    Label("待处理", systemImage: "tray")
                }
            }
            if model.account != nil {
                Button("退出登录", role: .destructive, action: requestSignOut)
            }
            #if DEBUG
            NavigationLink("组件演示") { EntryComponentsDemo() }
            #endif
        }
        .navigationTitle("设置")
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: model.pending.count)
        .confirmationDialog("退出登录？", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { Task { await signOut() } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("仍有 \(model.pending.count) 项待发送。退出后会移除这台 iPhone 上的队列和账本副本。")
        }
    }

    private func requestSignOut() {
        if model.pending.isEmpty {
            Task { await signOut() }
        } else {
            confirmSignOut = true
        }
    }
}
