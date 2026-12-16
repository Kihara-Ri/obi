// 对照 MorePage.tsx、page-transition-play.ts。保留同一底栏和父页滚动位置。
import ObiCore
import ObiReserve
import ObiSync
import SwiftUI

enum MoreDestination: String {
    case lookup = "查询", statistics = "账本", history = "交易记录", reserve = "找专辑", settings = "设置与备份"
}

enum MoreSwipe {
    static func commits(distance: CGFloat, velocity: CGFloat, width: CGFloat) -> Bool {
        distance > width * 0.3 || (distance > 30 && velocity > 450)
    }
}

struct MorePages: View {
    let model: LedgerModel
    let covers: CoverLoader?
    let context: TradeContext
    let reauthorize: () async -> Void
    let signOut: () async -> Void
    let select: (LedgerPage) -> Void
    @Binding var appearance: Int
    @Binding var destination: MoreDestination?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var current: MoreDestination?
    @State private var depth: CGFloat = 0
    @State private var slide: CGFloat = 0
    @State private var dragging = false
    @GestureState private var touch = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.ledgerLayer) private var layer

    var body: some View {
        let offset = reduced ? 0 : 1 - slide
        let modules = LedgerModules(model.snapshot)
        let doc = ReserveLedger(model.snapshot)
        let waiting = [doc.wanted.isEmpty ? nil : "想要 \(doc.wanted.count)",
                       doc.activeCount == 0 ? nil : "委托 \(doc.activeCount) 人"].compactMap { $0 }
        let sales = model.snapshot.sales.map(Sale.init).count { $0.status == "complete" }
        let count = model.snapshot.records.map(Record.init).count { $0.collected }
        ZStack {
            MoreRows(trading: modules.trading, ledger: modules.acquisition || modules.trading,
                     inventory: "\(count) 张", sales: sales > 0 ? "\(sales) 笔" : "",
                     waiting: waiting.joined(separator: " · "), local: model.isLocalSample,
                     appearance: $appearance, open: { ObiHaptics.press(); destination = $0 })
                .obiTitle("更多")
                .overlay { ObiInk.scrim.opacity(reduced || !layer.active ? 0 : (scheme == .dark ? 0.6 : 0.35) * depth) }
                .clipShape(RoundedRectangle(cornerRadius: reduced ? 0 : 22 * depth))
                .scaleEffect(reduced ? 1 : 1 - 0.08 * depth, anchor: UnitPoint(x: 0.5, y: 0.45))
                .allowsHitTesting(current == nil).accessibilityHidden(current != nil)
            if let current {
                child(current)
                    .toolbar(.hidden, for: .navigationBar)
                    .scrollContentBackground(.hidden).background(ObiInk.page)
                    .ledgerPageMotion()
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if current != .reserve {
                            ZStack {
                                Text(current.rawValue).obiType(.page, .semibold)
                                HStack {
                                    Button { ObiHaptics.tick(); destination = nil } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "chevron.left")
                                            Text("更多")
                                        }.frame(minHeight: 44)
                                    }
                                    Spacer()
                                    if current == .statistics || current == .history {
                                        LedgerCSV(model: model, sales: current == .history)
                                    }
                                }
                            }.foregroundStyle(ObiInk.text).buttonStyle(.plain).obiType(.row, .medium)
                                .padding(.horizontal, 16).frame(height: 64).padding(.bottom, 6).background(ObiInk.page)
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
                    .opacity(reduced ? slide : 1)
                    .shadow(color: ObiInk.scrim.opacity(reduced ? 0 : 0.16 * (1 - slide)), radius: 15, x: -10)
                    .visualEffect { effect, geometry in
                        effect.offset(x: geometry.size.width * offset)
                    }
                    .onAppear { animate(true) }
                    .allowsHitTesting(destination != nil)
                    .transition(.identity)
            }
        }
        .background(ObiInk.recess.opacity(reduced || !layer.active ? 0 : depth), ignoresSafeAreaEdges: [])
        .onChange(of: layer) { old, next in
            // 跨底栏时让当前子页退场；不和层级返回同时播放。
            if destination == nil && current != nil && (!next.visible || next.start == nil || next.active && !old.active) {
                current = nil
                depth = 0
                slide = 0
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
            if !flags.trading && (current == .reserve || current == .history)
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
            depth = target
        } completion: {
            if !entering && destination == nil { current = nil }
        }
        withAnimation(curve(entering ? 0.44 : 0.36, entering ? 0.11 : 0)) { slide = target }
        dragging = false
    }

    private func edge(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($touch) { _, active, _ in active = true }
            .onChanged { value in
                guard dragging || value.translation.width > abs(value.translation.height) else { return }
                dragging = true
                slide = min(1, max(0, 1 - value.translation.width / max(1, width)))
                depth = slide
            }.onEnded { value in
                guard dragging else { return }
                if MoreSwipe.commits(distance: value.translation.width, velocity: value.velocity.width, width: width) {
                    ObiHaptics.tick()
                    destination = nil
                }
                else { animate(true) }
            }
    }

    @ViewBuilder private func child(_ page: MoreDestination) -> some View {
        switch page {
        case .history:
            TradePage(context: context, openStock: { select(.stock) }, history: true, openShipping: { select(.trade) })
        case .lookup: LookupRootView(model: model, covers: covers)
        case .reserve: ReserveRootView(model: model, covers: covers, reauthorize: reauthorize, back: { destination = nil })
        case .statistics: StatisticsView(model: model)
        case .settings: SettingsView(model: model, signOut: signOut)
        }
    }
}
