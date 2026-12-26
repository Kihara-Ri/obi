// 撤销仅在请求仍由本机保留时出现，库存和详情共用这一条。样子见 IslandNotice（2026-12-26 改成灵动岛形 / 网页 Toast 同款）：
// 灵动岛机型从岛里长出、只占状态栏，不压页头；其他机型是顶部毛玻璃胶囊。「撤销」底部的细线随剩余时间退去。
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
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        GeometryReader { proxy in
            let island = vertical == .regular && proxy.safeAreaInsets.top >= IslandMetric.inset
            let item = ledger.pending.last {
                ($0.undoUntil ?? .distantPast) > now && $0.state == .waiting && !dismissed.contains($0.id)
            }
            VStack(spacing: 0) {
                if let item {
                    IslandNotice(kind: .ok, text: item.summary,
                                 action: .init(label: "撤销", busy: working) { undo(item.id) },
                                 until: item.undoUntil, island: island) { _ = dismissed.insert(item.id) }
                        .id(item.id)
                        .padding(.top, island ? 0 : 4)
                        .transition(.notice(island: island, reduced: reduced))
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .animation(reduced ? .easeOut(duration: 0.2) : .notice, value: item?.id)
            .ignoresSafeArea(edges: island ? .top : [])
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
