// 使用移动端浮动栏浏览同一本账，交易入口对照 web/src/pages/{ShippingPage,TradesPage}.tsx。
import ObiCore
import ObiSync
import ObiTrade
import SwiftUI

struct LedgerReauthorization: Sendable {
    let perform: @MainActor () async -> Void
}

extension EnvironmentValues {
    @Entry var ledgerReauthorization: LedgerReauthorization?
}

struct LedgerTabs: View {
    let model: LedgerModel
    let covers: CoverLoader?
    let reauthorize: () async -> Void
    let signOut: () async -> Void

    @AppStorage("obiAppearance") private var appearance = 0
    @State private var selection: LedgerPage = .stock
    @Environment(\.verticalSizeClass) private var verticalSize
    @Namespace private var shelfZoom
    @State private var path = NavigationPath()
    private enum Route: Hashable { case pending }
    @State private var child: MoreDestination?
    @State private var inventory = InventoryFlowActions()
    @State private var tucked = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var pages = PageHandoff()
    var body: some View {
        tabs.modifier(OrderFlightLayer(model: model, covers: covers, page: selection, history: child == .history))
            .overlay(alignment: .top) {
            if model.pending.contains(where: { $0.undoUntil != nil }) {
                UndoUpload(ledger: model).padding(.top, 52).entryTransition()
            }
        }
        .ledgerAnimation(value: model.pending.last?.undoUntil)
        .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
            #if DEBUG && targetEnvironment(simulator)
            .task {
                // AXe 注入延迟不稳定，复用真实切页入口测量中途反向与跨页打断。
                guard ProcessInfo.processInfo.arguments.contains("-ObiDockMotionCheck") else { return }
                do {
                    try await Task.sleep(for: .seconds(4))
                    select(.more)
                    try await Task.sleep(for: .milliseconds(90))
                    select(.stock)
                    try await Task.sleep(for: .milliseconds(800))
                    select(.more)
                    try await Task.sleep(for: .milliseconds(100))
                    select(.transit)
                    try await Task.sleep(for: .milliseconds(110))
                    select(.trade)
                    try await Task.sleep(for: .milliseconds(800))
                    select(.stock)
                } catch { return }
            }
            #endif
    }

    private func select(_ destination: LedgerPage) {
        if destination != .stock { inventory.selection.exit() }
        child = nil
        guard selection != destination else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        tucked = false
        selection = destination
        pages.request(destination, now: .now, reduced: reduced)
    }

    private func layer<Content: View>(_ page: LedgerPage, @ViewBuilder content: () -> Content) -> some View {
        let active = pages.current == page
        let transition = LedgerLayer(page: page, from: pages.previous, to: pages.current, start: pages.start)
        return content()
            .modifier(DockScrollReader(tucked: $tucked, active: active))
            .environment(\.ledgerLayer, transition)
            .opacity(transition.visible ? 1 : 0)
            .animation(nil, value: transition.visible)
            .allowsHitTesting(active).accessibilityHidden(!active)
            .zIndex(active ? 1 : 0)
    }

    private var tabs: some View {
        let modules = LedgerModules(model.snapshot)
        let circulation = modules.circulation
        let trading = modules.trading
        let tradeContext = TradeContext(ledger: model, covers: covers, openPending: openPending)
        let rejected = Set(TradeQueuePresentation(model.pending).entries.filter(\.needsAttention).map(\.id))
        return NavigationStack(path: $path) {
            ZStack {
                if modules.galleryHome {
                    layer(.gallery) { CoverWall(model: model, covers: covers, gallery: .constant(true), standalone: true) }
                }
                layer(.stock) {
                    InventoryView(model: model, covers: covers, reauthorize: reauthorize, showPending: openPending, flow: inventory)
                }
                if circulation {
                    layer(.transit) { TransitView(model: model, covers: covers) { inventory.destination = .overseas; select(.stock) } }
                }
                if trading {
                    layer(.trade) { TradePage(context: tradeContext, openStock: { inventory.destination = .domestic; select(.stock) }) }
                }
                layer(.more) {
                    MorePages(model: model, covers: covers, context: tradeContext, reauthorize: reauthorize,
                              signOut: signOut, select: select, appearance: $appearance, destination: $child)
                }
            }
            .background(ObiInk.page).safeAreaInset(edge: .bottom, spacing: 0) {
                LedgerDock(model: model, inventory: inventory, selection: selection, nested: child != nil,
                           tucked: tucked, reauthorize: reauthorize, select: select)
            }
            .ignoresSafeArea(.keyboard, edges: selection == .stock && verticalSize == .regular ? .bottom : [])
            .environment(\.shelfNamespace, shelfZoom).environment(\.shelfPath, $path)
            .navigationDestination(for: ShelfZoom.self) { route in
                ShelfDetailPager(route: route, model: model, covers: covers, namespace: shelfZoom)
            }
            .copyDetails(model: model, covers: covers)
            .navigationDestination(for: Route.self) { _ in PendingOperationsView(model: model) }
        }
        .task(id: pages.start) {
            guard let start = pages.start, !Task.isCancelled else { return }
            start.begin(at: .now)
            do { try await Task.sleep(for: .milliseconds(reduced ? 120 : 590)) } catch { return }
            if pages.start == start { pages.start = nil }
        }
        .task(id: selection) {
            let target = selection
            guard pages.current != target else { return }
            do { try await ContinuousClock().sleep(until: pages.ready) } catch { return }
            guard !Task.isCancelled, target == selection else { return }
            pages.request(target, now: .now, reduced: reduced)
        }
        .onChange(of: modules.galleryHome, initial: true) { old, home in
            if old == home && home { selection = .gallery; pages = PageHandoff(initial: .gallery) }
            if !home && selection == .gallery { select(.stock) }
        }
        .onChange(of: circulation) { _, enabled in
            if !enabled && selection == .transit { select(.stock) }
        }
        .onChange(of: trading) { _, enabled in
            if !enabled && selection == .trade { select(.stock) }
        }
        .environment(\.tradeContext, tradeContext)
        .environment(\.ledgerReauthorization, LedgerReauthorization { await reauthorize() })
        .sensoryFeedback(.error, trigger: rejected) { old, new in !new.subtracting(old).isEmpty }
        .ledgerAnimation(value: circulation)
        .ledgerAnimation(value: trading)

    }

    private func openPending() {
        path = NavigationPath([Route.pending])
        select(.more)
    }
}
