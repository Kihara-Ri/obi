// 对照 MorePage.tsx、page-transition-play.ts。保留同一底栏和父页滚动位置。
import ObiCore
import ObiReserve
import ObiSync
import SwiftUI

enum MoreDestination: String {
    case lookup = "查询", statistics = "账本", history = "交易记录", wanted = "想要", reserve = "委托", settings = "设置与备份"
}

enum MoreSwipe {
    static func commits(distance: CGFloat, velocity: CGFloat, width: CGFloat) -> Bool {
        distance > width * 0.3 || (distance > 30 && velocity > 450)
    }
}

/// 二级页的进退进度。单独放在引用里，动画和拖动只刷新读它的外壳，不重算账本和子页内容。
@MainActor @Observable final class MoreMotion {
    var depth: CGFloat = 0
    var slide: CGFloat = 0
}

struct MorePages: View {
    let model: LedgerModel
    let covers: CoverLoader?
    let context: TradeContext
    let reauthorize: () async -> Void
    let signOut: LedgerSignOut
    let select: (LedgerPage) -> Void
    @Binding var appearance: Int
    @Binding var destination: MoreDestination?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var current: MoreDestination?
    @State private var motion = MoreMotion()
    @State private var dragging = false
    @GestureState private var touch = false
    @Environment(\.ledgerSlot) private var slot
    private var layer: LedgerLayer { slot?.layer ?? .stationary }

    var body: some View {
        let modules = LedgerModules(modules: model.tables.modules)
        ZStack {
            MoreSummary(model: model, modules: modules, appearance: $appearance) { ObiHaptics.press(); destination = $0 }
                .modifier(FullPage(effect: MoreParent(motion: motion)))
                .allowsHitTesting(current == nil).accessibilityHidden(current != nil)
            if let current {
                page(current)
                    .modifier(MoreChild(motion: motion))
                    // 先让子页在屏外排好版，下一帧再起动画，免得首次布局吃掉前半段。
                    .task {
                        do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                        if destination != nil && !dragging { animate(true) }
                    }
                    .allowsHitTesting(destination != nil)
                    .transition(.identity)
            }
        }
        .background { MoreRecess(motion: motion) }
        .onChange(of: layer) { old, next in
            // 跨底栏时让当前子页退场；不和层级返回同时播放。
            if destination == nil && current != nil && (!next.visible || next.start == nil || next.active && !old.active) {
                current = nil
                motion.depth = 0
                motion.slide = 0
                dragging = false
            }
        }
        .onChange(of: destination) { _, target in
            if let target {
                if current == target { animate(true) }
                current = target
            } else {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                if layer.active { animate(false) }
            }
        }
        .onChange(of: touch) { _, active in
            if !active && dragging && destination != nil { animate(true) }
        }
        .onChange(of: modules) { _, flags in
            if !flags.trading && (current == .wanted || current == .reserve || current == .history)
                || !flags.trading && !flags.acquisition && current == .statistics { destination = nil }
        }
    }

    private func animate(_ entering: Bool) {
        let target: CGFloat = entering ? 1 : 0
        let curve: (Double, Double) -> Animation = { duration, delay in
            if dragging { return .timingCurve(0.2, 0.8, 0.3, 1, duration: 0.22) }
            return reduced ? .linear(duration: 0.12) :
                .timingCurve(0.4, 0, 0.2, 1, duration: duration).delay(delay)
        }
        withAnimation(curve(entering ? 0.34 : 0.38, entering ? 0 : 0.12), completionCriteria: .removed) {
            motion.depth = target
        } completion: {
            if !entering && destination == nil { current = nil }
        }
        withAnimation(curve(entering ? 0.44 : 0.36, entering ? 0.11 : 0)) { motion.slide = target }
        dragging = false
    }

    private func edge(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($touch) { _, active, _ in active = true }
            .onChanged { value in
                guard dragging || value.translation.width > abs(value.translation.height) else { return }
                dragging = true
                motion.slide = min(1, max(0, 1 - value.translation.width / max(1, width)))
                motion.depth = motion.slide
            }.onEnded { value in
                guard dragging else { return }
                if MoreSwipe.commits(distance: value.translation.width, velocity: value.velocity.width, width: width) {
                    ObiHaptics.tick()
                    destination = nil
                }
                else { animate(true) }
            }
    }

    private func page(_ current: MoreDestination) -> some View {
        child(current)
            .toolbar(.hidden, for: .navigationBar)
            .scrollContentBackground(.hidden).background(ObiInk.page)
            .ledgerPageMotion()
            .safeAreaInset(edge: .top, spacing: 0) {
                if current != .reserve && current != .wanted {
                    ZStack {
                        Text(current.rawValue).obiType(.page, .semibold).headerLabel()
                        HStack {
                            Button { ObiHaptics.tick(); destination = nil } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "chevron.left")
                                    Text("更多")
                                }.headerLabel().frame(minHeight: 44).contentShape(Rectangle())
                            }
                            Spacer()
                            if current == .statistics || current == .history {
                                LedgerCSV(model: model, sales: current == .history)
                            }
                        }
                    }.foregroundStyle(ObiInk.text).buttonStyle(.plain).obiType(.row, .medium)
                        .padding(.horizontal, 16).frame(height: 64).padding(.bottom, 6).headerShield()
                        .ledgerPageMotion(header: true)
                }
            }
            .overlay(alignment: .leading) {
                if !reduced {
                    GeometryReader { proxy in
                        Color.clear.frame(width: 28).contentShape(Rectangle())
                            .gesture(edge(width: proxy.size.width))
                    }.accessibilityHidden(true)
                }
            }
            .accessibilityAction(.escape) { destination = nil }
    }

    @ViewBuilder private func child(_ page: MoreDestination) -> some View {
        switch page {
        case .history:
            TradePage(context: context, openStock: { select(.stock) }, history: true, openShipping: { select(.trade) })
        case .lookup: LookupRootView(model: model, covers: covers)
        case .wanted, .reserve:
            ReserveRootView(tab: page == .wanted ? .mine : .orders, model: model, covers: covers,
                            reauthorize: reauthorize, back: { destination = nil })
        case .statistics: StatisticsView(model: model)
        case .settings: SettingsView(model: model, signOut: signOut)
        }
    }
}
