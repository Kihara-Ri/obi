// 撤销仅在请求仍由本机保留时出现，库存和详情共用这一条。样子见 IslandNotice（2026-12-26 改成灵动岛形 / 网页 Toast 同款）：
// 灵动岛机型在状态栏下方的页头中央展开紧凑黑色胶囊，保留两侧按钮及正文；其他机型是顶部毛玻璃胶囊。「撤销」底部的细线随剩余时间退去。
// 点通知或向上轻扫先收起这一条（撤销窗口照常到期）。放在 LedgerTabs 的顶部浮层，不占布局，常驻挂载好让收起也有动画。
import ObiSync
import SwiftUI

struct UndoUpload: View {
    let ledger: LedgerModel
    @State private var error: String?
    @State private var working = false
    @State private var dismissed: Set<UUID> = []
    /// 只在下一个撤销窗口到期时醒一次，不再每秒刷新。
    @State private var now = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        NoticeOverlay { island in
            let item = ledger.pending.last {
                ($0.undoUntil ?? .distantPast) > now && $0.state == .waiting && !dismissed.contains($0.id)
            }
            VStack(spacing: 0) {
                if let item {
                    IslandNotice(kind: .ok, text: item.summary,
                                 action: .init(label: "撤销", busy: working) { undo(item.id) },
                                 until: item.undoUntil, island: island) { _ = dismissed.insert(item.id) }
                        .id(item.id)
                        .transition(.notice(island: island, reduced: reduced))
                }
            }
            .animation(reduced ? .easeOut(duration: 0.2) : .notice, value: item?.id)
        }
        .task(id: ledger.pending.compactMap(\.undoUntil).max()) {
            now = .now
            while let next = ledger.pending.compactMap(\.undoUntil).filter({ $0 > now }).min() {
                do { try await Task.sleep(for: .seconds(next.timeIntervalSinceNow + 0.05)) } catch { return }
                now = .now
            }
        }
        .alert("无法撤销", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func undo(_ id: UUID) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do { try await ledger.undo(id); ObiHaptics.tick() }
            catch { self.error = error.localizedDescription }
        }
    }
}

/// 岛形通知的起始动画尺寸（pt）；真实系统安全区决定通知位置。
enum IslandMetric {
    static let gap: CGFloat = 4
    static let width: CGFloat = 126
    static let height: CGFloat = 37
    static let radius: CGFloat = 22
    /// 灵动岛机型的安全区顶部是 59 / 62，刘海机型 44–50。
    static let inset: CGFloat = 51
    static let maxWidth: CGFloat = 224
    static let rowHeight: CGFloat = 44
    /// 为两侧页面导航按钮预留各 72pt；窄屏也不可跨出侧边。
    static let sideGutter: CGFloat = 72
    static func availableWidth(_ width: CGFloat) -> CGFloat {
        min(maxWidth, max(0, width - 2 * sideGutter))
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
