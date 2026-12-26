// 底部浮动栏和批量条。单独成一个视图，勾选唱片时只刷新这里，不连带重算各个常驻页面。
import ObiCore
import ObiSync
import SwiftUI

struct LedgerDock: View {
    let model: LedgerModel
    let inventory: InventoryFlowActions
    let selection: LedgerPage
    let nested: Bool
    let tucked: Bool
    let select: (LedgerPage) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        let modules = LedgerModules(modules: model.tables.modules)
        let groups = SharedGroups.of(model.tables.records)
        var items: [MobileDock.Item] = [
            .init(id: .stock, label: modules.circulation ? "库存" : "收藏",
                  count: groups.inventoryCount(circulationEnabled: modules.circulation))
        ]
        if modules.galleryHome {
            items.insert(.init(id: .gallery, label: "展示", count: 0), at: 0)
        }
        if modules.circulation {
            items.append(.init(id: .transit, label: "在途", count: groups.count(in: .transit)))
        }
        if modules.trading {
            items.append(.init(id: .trade, label: "售出中", count: groups.count(in: .shipping)))
        }
        items.append(.init(id: .more, label: "更多", count: 0))
        let editing = selection == .stock && inventory.bulkActions != nil
        let hidden = tucked && !voiceOver && !editing
        return VStack(spacing: 0) {
            ZStack {
                if editing, let actions = inventory.bulkActions {
                    InventoryBulkBar(actions: actions, flow: inventory, ledger: model)
                        .transition(.offset(y: 12).combined(with: .opacity))
                } else {
                    MobileDock(items: items, selection: selection) { target in
                        if target != selection || nested { ObiHaptics.press() }
                        select(target)
                    }.transition(.opacity)
                }
            }.animation(reduced ? nil : LedgerMotion.slide, value: editing)
        }
        .frame(maxWidth: .infinity)
        .offset(y: hidden ? 112 : 0)
        .opacity(hidden ? 0 : 1)
        .allowsHitTesting(!hidden).accessibilityHidden(hidden)
        .animation(reduced ? nil : .timingCurve(0.2, 0.8, 0.3, 1, duration: 0.28), value: hidden)
        .ledgerAnimation(value: model.pending.count)
    }
}

extension View {
    func ledgerDock<Dock: View>(@ViewBuilder _ dock: () -> Dock) -> some View {
        modifier(LedgerDockPlacement(dock: dock()))
    }
}

/// 离屏幕底的距离对照网页 --nav-bottom（安全区 − 14），贴近 Home 指示条上沿。
/// 横屏安全区矮，至少留 14 才不被指示条压住；没有指示条时留 8。
enum LedgerDockGeometry {
    static func drop(bottom: CGFloat) -> CGFloat {
        // iPhone 的底部系统安全区至多 34pt；键盘抬高可用区域时不把底栏压进键盘。
        guard bottom <= 44 else { return 0 }
        return bottom - (bottom > 0 ? max(14, bottom - 14) : 8)
    }
}

private struct LedgerDockPlacement<Dock: View>: ViewModifier {
    let dock: Dock

    func body(content: Content) -> some View {
        // 与本帧布局一起读安全区，不经 onChange 写入初始为零的状态。
        GeometryReader { proxy in
            let drop = LedgerDockGeometry.drop(bottom: proxy.safeAreaInsets.bottom)
            content.safeAreaInset(edge: .bottom, spacing: 0) { dock.padding(.bottom, -drop) }
        }
    }
}
