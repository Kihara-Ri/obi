// 同步状态随系统标签栏附件折叠，两种位置都可发起重新授权。
import ObiSync
import SwiftUI

struct SyncStatusBar: View {
    let model: LedgerModel
    let reauthorize: () async -> Void

    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    private var isInline: Bool { placement == .inline }

    var body: some View {
        let status = phaseStatus
        let label = Label(isInline ? status.shortTitle : status.title, systemImage: status.symbol)
            .lineLimit(isInline ? 1 : 2)
            .contentTransition(.opacity)
            .accessibilityLabel(status.title)

        HStack {
            Group {
                if model.phase == .needsLogin {
                    Button {
                        Task { await reauthorize() }
                    } label: {
                        label
                    }
                    .buttonStyle(.borderless)
                    .transition(.opacity)
                } else {
                    label
                        .foregroundStyle(ObiInk.muted)
                        .transition(.opacity)
                }
            }
            .layoutPriority(1)
            if !model.pending.isEmpty {
                let needsReview = model.pending.contains { $0.state != .waiting }
                let title = "\(model.pending.count) 项" + (needsReview ? "待处理" : "待发送")
                Text(isInline ? "\(model.pending.count) " + (needsReview ? "待处理" : "待发") : title)
                    .foregroundStyle(ObiInk.muted)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .accessibilityLabel(title)
                    .transition(.opacity)
            }
        }
        .obiType(.control)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .ledgerAnimation(value: placement)
        .ledgerAnimation(value: model.phase)
        .ledgerAnimation(value: model.lastSynced)
        .ledgerAnimation(value: model.pending.count)
    }

    private var phaseStatus: (title: String, shortTitle: String, symbol: String) {
        switch model.phase {
        case .idle:
            guard let date = model.lastSynced else { return ("尚未同步", "尚未同步", "clock") }
            return ("上次同步 \(date.formatted(date: .numeric, time: .shortened))", "已同步", "clock")
        case .syncing:
            return ("正在同步", "同步中", "arrow.trianglehead.clockwise")
        case .offline:
            return ("离线", "离线", "wifi.slash")
        case .needsLogin:
            return ("需要重新登录", "重新登录", "person.badge.key")
        case .failed(let message):
            return ("同步失败：\(message)", "同步失败", "exclamationmark.triangle")
        }
    }
}
