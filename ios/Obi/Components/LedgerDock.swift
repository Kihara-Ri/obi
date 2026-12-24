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
    let reauthorize: () async -> Void
    let select: (LedgerPage) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        let modules = LedgerModules(model.snapshot)
        let groups = SharedGroups.of(model.snapshot.records)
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
        return VStack(spacing: 4) {
            if !model.isLocalSample && (model.phase != .idle || !model.pending.isEmpty) {
                SyncStatusBar(model: model, reauthorize: reauthorize)
                    .padding(.vertical, 5).obiPanel().padding(.horizontal, 12).entryTransition()
            }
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
        .ledgerAnimation(value: model.phase)
        .ledgerAnimation(value: model.pending.count)
    }
}
