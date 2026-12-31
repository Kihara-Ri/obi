// 所有业务写入完成后展示统一通知；仅在真实撤销期内显示撤销按钮。
import ObiSync
import SwiftUI

struct UndoUpload: View {
    let ledger: LedgerModel
    var covers: CoverLoader?
    @State private var error: String?
    @State private var working = false
    @State private var dismissedID: UUID?
    @State private var expandedNotice = ExpandedUndoNotice()
    @State private var fallbackID: UUID?
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var latest: LedgerWriteNotice? {
        if let receipt = ledger.lastWriteNotice { return receipt }
        // 重新启动时，仅恢复尚未过期的可撤销操作。
        return ledger.pending.last(where: { ($0.undoUntil ?? .distantPast) > now && $0.state == .waiting })
            .map { LedgerWriteNotice(id: $0.id, summary: $0.summary, path: $0.path, undoUntil: $0.undoUntil, body: $0.body) }
    }

    private var visible: LedgerWriteNotice? {
        guard let latest, latest.id != dismissedID, latest.expiresAt > now else { return nil }
        return latest
    }

    private func pending(_ notice: LedgerWriteNotice) -> PendingOperation? {
        ledger.pending.first { $0.id == notice.id }
    }

    private func status(_ notice: LedgerWriteNotice) -> OperationNoticeStatus {
        if case .needsAttention? = pending(notice)?.state { return .attention }
        return canUndo(notice) ? .saved : .recorded
    }

    private func canUndo(_ notice: LedgerWriteNotice) -> Bool {
        guard let entry = pending(notice), entry.state == .waiting,
              let deadline = entry.undoUntil, deadline > now else { return false }
        return true
    }

    var body: some View {
        NoticeOverlay { island in noticeContent(island: island) }
        .onDisappear { expandedNotice.hide(immediate: true) }
        .task(id: latest?.id) {
            now = .now
            guard let expires = latest?.expiresAt, expires > now else { return }
            do { try await Task.sleep(for: .seconds(expires.timeIntervalSinceNow + 0.05)) } catch { return }
            now = .now
        }
        .alert("无法撤销", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func noticeContent(island: Bool) -> some View {
        let item = visible
        let state: OperationNoticeStatus? = item.map { status($0) }
        let key = "\(island):\(item?.id.uuidString ?? ""):\(state?.rawValue ?? ""):\(scenePhase)"
        return VStack(spacing: 0) {
            if let item, !island || fallbackID == item.id {
                fallback(item, island: island)
            }
        }
        .animation(reduced ? .easeOut(duration: 0.2) : .notice, value: item?.id)
        .animation(reduced ? .easeOut(duration: 0.2) : .notice, value: fallbackID)
        .task(id: key) { await show(item, island: island) }
    }

    private func fallback(_ item: LedgerWriteNotice, island: Bool) -> some View {
        let action: IslandNotice.Action? = canUndo(item) ? .init(label: "撤销", busy: working, run: { undo(item.id) }) : nil
        return IslandNotice(kind: status(item).kind, text: item.summary, action: action,
                            until: canUndo(item) ? item.undoUntil : nil, island: island,
                            dismiss: { dismiss(item.id) })
            .id(item.id)
            .transition(.notice(island: island, reduced: reduced))
    }

    private func show(_ item: LedgerWriteNotice?, island: Bool) async {
        guard scenePhase == .active, island, let item, item.expiresAt > .now else {
            expandedNotice.hide(immediate: scenePhase != .active)
            fallbackID = nil
            return
        }
        try? await Task.sleep(for: item.presentationDelay)
        guard !Task.isCancelled, item.expiresAt > .now else { return }
        let action: (@MainActor () -> Void)?
        if canUndo(item) { action = { undo(item.id) } } else { action = nil }
        let shown = expandedNotice.show(id: item.id, text: item.summary, until: item.undoUntil, reduced: reduced,
                                        status: status(item),
                                        art: NoticeArt.find(item.refs, in: ledger.snapshot), loader: covers, undo: action, dismiss: { dismiss(item.id) })
        fallbackID = shown ? nil : item.id
    }

    private func dismiss(_ id: UUID) {
        dismissedID = id
        expandedNotice.hide()
    }

    private func undo(_ id: UUID) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do { try await ledger.undo(id); ObiHaptics.tick() }
            catch { expandedNotice.hide(immediate: true); self.error = error.localizedDescription }
        }
    }
}

/// 岛形通知的起始动画尺寸（pt）；真实系统安全区决定通知位置。
enum IslandMetric {
    static let gap: CGFloat = 4
    static let width: CGFloat = 126
    static let height: CGFloat = 37
    static let radius: CGFloat = 30
    /// 灵动岛机型的安全区顶部是 59 / 62，刘海机型 44–50。
    static let inset: CGFloat = 51
    static let sideGutter: CGFloat = 11
    static let rowHeight: CGFloat = 60
    static func availableWidth(_ width: CGFloat) -> CGFloat {
        max(0, width - 2 * sideGutter)
    }
}

/// 只在安全区内放置通知，动画及通知内容始终不进入系统状态栏。
struct NoticeOverlay<Content: View>: View {
    @Environment(\.verticalSizeClass) private var vertical
    @ViewBuilder var content: (Bool) -> Content

    var body: some View {
        GeometryReader { proxy in
            let island = vertical == .regular && proxy.safeAreaInsets.top >= IslandMetric.inset
            content(island)
                .frame(maxWidth: island ? IslandMetric.availableWidth(proxy.size.width) : .infinity)
                .frame(maxWidth: .infinity, alignment: .top)
                .padding(.top, IslandMetric.gap)
        }
    }
}
