// 主页面顶部的同步提示：排在页头上方，把页面整体推下，不遮内容。需要处理的状态用黄底，并带一个直接能点的动作。
// 一秒内就完成的同步不出现，免得每次保存页面都上下跳。「撤销」浮条显示期间让位给它。
// 灵动岛机型上「正在同步」这类进行中状态改由岛两侧显示（SyncIsland），不推页面；超过 8 秒还没完才退回横条。
import ObiSync
import SwiftUI

struct SyncNotice: View {
    let model: LedgerModel
    var covers: CoverLoader?
    let reauthorize: () async -> Void
    let openPending: () -> Void
    @State private var shown: Content?
    @State private var island = SyncIsland()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.accessibilityReduceMotion) private var reduced

    enum Action: Equatable {
        case login, review, retry
        var label: String {
            switch self {
            case .login: "登录"
            case .review: "查看"
            case .retry: "重试"
            }
        }
    }

    struct Content: Equatable {
        let title: String
        let symbol: String
        var action: Action?
        var brief = false
        /// 岛右侧的几个字；nil 表示这个状态要留在页面里（离线、要动手、出错）。
        var progress: String?

        /// 没有要说的返回 nil。要用户动手的排在前面。
        init?(phase: SyncPhase, waiting: Int, review: Int, merging: Int = 0, local: Bool = false) {
            let queued = waiting > 0 ? "　\(waiting) 项待发送" : ""
            if phase == .needsLogin {
                (title, symbol, action) = ("需要重新登录" + queued, "person.badge.key", .login)
            } else if review > 0 {
                (title, symbol, action) = ("\(review) 项需要处理", "exclamationmark.circle", .review)
            } else if case .failed(let message) = phase {
                (title, symbol, action) = ((local ? "本机账本出错：" : "同步失败：") + message, "exclamationmark.triangle", .retry)
            } else if local {
                return nil
            } else if merging > 0 {
                (title, symbol) = ((phase == .offline ? "离线　本机账本还有 " : "正在并入本机账本　剩 ") + "\(merging) 项",
                                   phase == .offline ? "wifi.slash" : "arrow.trianglehead.clockwise")
                if phase != .offline { progress = "剩 \(merging)" }
            } else if phase == .offline {
                (title, symbol) = ("离线" + queued, "wifi.slash")
            } else if phase == .syncing || waiting > 0 {
                (title, symbol, brief) = ("正在同步" + queued, "arrow.trianglehead.clockwise", true)
                progress = waiting > 0 ? "\(waiting) 项" : "同步中"
            } else { return nil }
        }
    }

    private struct Trigger: Equatable { let content: Content?, undo: Date?, notice: Date?, active: Bool, portrait: Bool }

    private var trigger: Trigger {
        let active = scenePhase == .active, portrait = vertical == .regular
        guard !model.isLocalSample else { return Trigger(content: nil, undo: nil, notice: nil, active: active, portrait: portrait) }
        let review = model.pending.count { $0.state != .waiting }
        return Trigger(content: Content(phase: model.phase, waiting: model.pending.count - review, review: review,
                                        merging: model.mergeRemaining, local: model.isLocal),
                       undo: model.pending.compactMap(\.undoUntil).max(),
                       notice: model.lastWriteNotice?.expiresAt, active: active, portrait: portrait)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let shown { bar(shown).padding(.horizontal, 16).padding(.top, 4).entryTransition() }
        }
        .frame(maxWidth: .infinity)
        .ledgerAnimation(value: shown)
        .task(id: trigger) { await update(trigger) }
        .onDisappear { island.hide(immediate: true) }
    }

    private func update(_ next: Trigger) async {
        // 内容没换类型时岛保持原样，只改字；离开进行中状态、切后台或横屏就收回。
        if next.content?.progress == nil || !next.active || !next.portrait { island.hide(immediate: !next.active) }
        guard let content = next.content else { shown = nil; return }
        let undo = max(0, next.undo?.timeIntervalSinceNow ?? 0)
        if undo > 0 { shown = nil; island.hide() }
        // 保存提示也占着岛的位置，等它收起再出现。
        let notice = content.progress == nil ? 0 : max(0, next.notice?.timeIntervalSinceNow ?? 0)
        if notice > 0 { island.hide() }
        let delay = max(undo, notice, shown == nil && !island.isShown && content.brief ? 1 : 0)
        if delay > 0 {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
        }
        if let progress = content.progress, next.active, next.portrait,
           island.show(text: progress, label: content.title, reduced: reduced,
                       art: NoticeArt.find(model.pending.first.map { LedgerWriteNotice.refs(in: $0.body) } ?? [], in: model.snapshot),
                       loader: covers) {
            shown = nil
            do { try await Task.sleep(for: .seconds(island.remaining)) } catch { return }
            island.hide()
        }
        shown = content
    }

    private func bar(_ content: Content) -> some View {
        let urgent = content.action != nil
        return HStack(spacing: 8) {
            ObiIcon(.system(content.symbol), 18)
            Text(content.title).lineLimit(2).monospacedDigit().contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action = content.action {
                Button(action.label) { perform(action) }
                    .buttonStyle(.plain).fontWeight(.semibold)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()).entryTransition()
            }
        }
        .obiType(.control, .medium)
        .foregroundStyle(urgent ? ObiInk.black : ObiInk.text)
        .padding(.horizontal, 14).frame(minHeight: 44)
        .obiPanel(WebMetric.summaryRadius, fill: urgent ? ObiInk.yellow : ObiInk.panel)
        .accessibilityElement(children: .contain)
    }

    private func perform(_ action: Action) {
        switch action {
        case .login: Task { await reauthorize() }
        case .review: openPending()
        case .retry: Task { await model.refresh() }
        }
    }
}
