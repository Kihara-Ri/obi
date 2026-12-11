// 同步状态放在导航栏上方，链接到同一账户的重新授权操作。
import ObiSync
import SwiftUI

struct SyncStatusBar: View {
    let model: LedgerModel
    let reauthorize: () async -> Void

    var body: some View {
        Group {
            if model.phase != .idle || model.lastSynced != nil || !model.pending.isEmpty {
                VStack(alignment: .leading) {
                    phaseLabel
                        .contentTransition(.opacity)
                    if !model.pending.isEmpty {
                        Label("\(model.pending.count) 项待发送", systemImage: "tray")
                            .contentTransition(.numericText())
                            .transition(.opacity)
                    }
                }
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                .padding(.vertical, 6)
                .background(.background)
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder private var phaseLabel: some View {
        switch model.phase {
        case .idle:
            if let date = model.lastSynced {
                Label {
                    Text("上次同步 \(date.formatted(date: .numeric, time: .shortened))")
                } icon: {
                    Image(systemName: "clock")
                }
                .foregroundStyle(.secondary)
            }
        case .syncing:
            Label("正在同步", systemImage: "arrow.trianglehead.clockwise")
        case .offline:
            Label("离线", systemImage: "wifi.slash")
        case .needsLogin:
            Button {
                Task { await reauthorize() }
            } label: {
                Label("需要重新登录", systemImage: "person.badge.key")
            }
        case .failed(let message):
            Label("同步失败：\(message)", systemImage: "exclamationmark.triangle")
        }
    }
}
