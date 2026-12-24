// 退出登录时选择把账本留在本机，或清除本机数据。留下前先下载图片，缺图时再问一次（D-074）。
import ObiSync
import SwiftUI

/// 退出账户的几种做法，由 AccountRoot 提供。
struct LedgerSignOut {
    typealias Progress = @MainActor @Sendable (Int, Int) -> Void
    var clear: () async -> Void = {}
    var prepare: (@escaping Progress) async throws -> OfflineCopyReport = { _ in OfflineCopyReport(missingImages: 0, hasFavorites: true) }
    var cancel: () async -> Void = {}
    var keep: () async throws -> Void = {}
}

struct SignOutRow: View {
    let model: LedgerModel
    let signOut: LedgerSignOut
    @State private var choosing = false
    @State private var copying: Task<Void, Never>?
    @State private var progress: (done: Int, total: Int) = (0, 0)
    @State private var incomplete: OfflineCopyReport?
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(model.isLocal ? "清除本机账本" : "退出登录", role: .destructive) { choosing = true }
                .foregroundStyle(ObiInk.red).frame(minHeight: 44).disabled(copying != nil)
            if copying != nil {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(progress.total > 0 ? "正在留下图片 \(progress.done) / \(progress.total)" : "正在留下账本…")
                        .monospacedDigit().contentTransition(.opacity)
                    Spacer()
                    Button("取消") { copying?.cancel() }.foregroundStyle(ObiInk.link).frame(minWidth: 44, minHeight: 44)
                }.obiType(.control).foregroundStyle(ObiInk.muted).entryTransition()
            }
        }
        .ledgerAnimation(value: copying != nil)
        .confirmationDialog(model.isLocal ? "清除本机账本？" : "退出登录？", isPresented: $choosing, titleVisibility: .visible) {
            if !model.isLocal { Button("留在本机继续用") { keep() } }
            Button(model.isLocal ? "清除" : "清除本机数据并退出", role: .destructive) { Task { await signOut.clear() } }
            Button("取消", role: .cancel) {}
        } message: { Text(message) }
        .confirmationDialog("有内容没能留下", isPresented: Binding(get: { incomplete != nil }, set: { _ in }),
                            titleVisibility: .visible, presenting: incomplete) { _ in
            Button("仍然留在本机") { finish() }
            Button("取消", role: .cancel) { incomplete = nil; Task { await signOut.cancel() } }
        } message: { report in
            Text([report.missingImages > 0 ? "\(report.missingImages) 张图片没取到，本机会缺图。" : nil,
                  report.hasFavorites ? nil : "「我喜欢」没取到，本机从空白开始。"].compactMap { $0 }.joined() + "服务器上的内容不受影响。")
        }
        .alert("没能留在本机", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("好") { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private var message: String {
        if model.isLocal { return "账本只存在这台 iPhone 上，清除后无法找回。想保留可以先连接服务器。" }
        let waiting = model.pending.count + model.mergeRemaining
        return "留在本机：账本和图片存到这台 iPhone，不连服务器也能记账，以后重新连接只并入这期间的改动。\n清除：移除本机草稿、待发队列和账本副本"
            + (waiting > 0 ? "，其中 \(waiting) 项还没有传到服务器。" : "。")
    }

    private func keep() {
        guard copying == nil else { return }
        progress = (0, 0)
        copying = Task {
            defer { copying = nil }
            do {
                let report = try await signOut.prepare { progress = ($0, $1) }
                if report.missingImages > 0 || !report.hasFavorites { incomplete = report } else { try await signOut.keep() }
            } catch { show(error) }
        }
    }

    private func finish() {
        incomplete = nil
        Task { do { try await signOut.keep() } catch { show(error) } }
    }

    private func show(_ error: any Error) {
        guard !(error is CancellationError) else { return }
        failure = (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
