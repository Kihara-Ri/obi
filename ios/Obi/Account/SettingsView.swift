// 显示账户、待处理和回收站入口，对照 web/src/pages/settings/DataSettings.tsx。
import ObiFlow
import ObiSync
import SwiftUI

struct SettingsView: View {
    let model: LedgerModel
    let signOut: () async -> Void

    @State private var confirmSignOut = false

    var body: some View {
        let trashCount = TrashReadModel(snapshot: model.snapshot).count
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
            Section("数据") {
                NavigationLink {
                    TrashView(ledger: model)
                } label: {
                    LabeledContent {
                        if trashCount > 0 {
                            Text("\(trashCount) 张").foregroundStyle(.secondary)
                                .contentTransition(.numericText())
                                .entryTransition()
                        }
                    } label: {
                        Label("回收站", systemImage: "trash")
                    }
                }
            }
            if model.account != nil {
                Button("退出登录", role: .destructive, action: requestSignOut)
            }
        }
        .navigationTitle("设置")
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: model.pending.count)
        .ledgerAnimation(value: trashCount)
        .confirmationDialog("退出登录？", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { Task { await signOut() } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("仍有 \(model.pending.count) 项操作待处理。退出后会移除这台 iPhone 上的队列和账本副本。")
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
