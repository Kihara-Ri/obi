// 「更多」二级页推入时的外壳：父页凹陷、子页滑入和底色。只有这里读动画进度，对照 page-transition-play.ts。
import ObiCore
import ObiReserve
import ObiSync
import SwiftUI

struct MoreParent: ViewModifier {
    let motion: MoreMotion
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @Environment(\.ledgerSlot) private var slot

    func body(content: Content) -> some View {
        let depth = reduced ? 0 : motion.depth
        content
            .overlay(ObiInk.scrim.opacity(slot?.layer.active != false ? (scheme == .dark ? 0.6 : 0.35) * depth : 0).allowsHitTesting(false))
            .clipShape(RoundedRectangle(cornerRadius: 22 * depth))
            .scaleEffect(1 - 0.08 * depth, anchor: UnitPoint(x: 0.5, y: 0.45))
    }
}

struct MoreChild: ViewModifier {
    let motion: MoreMotion
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        let slide = motion.slide
        let offset = reduced ? 0 : 1 - slide
        content
            // 阴影只画在一块纯色底上。直接加在页面上，每一帧都要把整页内容重新描一遍轮廓。
            .background {
                Rectangle().fill(ObiInk.page)
                    .shadow(color: ObiInk.scrim.opacity(reduced ? 0 : 0.16 * (1 - slide)), radius: 15, x: -10)
                    .ignoresSafeArea()
            }
            .opacity(reduced ? slide : 1)
            .visualEffect { effect, geometry in
                effect.offset(x: geometry.size.width * offset)
            }
    }
}

struct MoreRecess: View {
    let motion: MoreMotion
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.ledgerSlot) private var slot

    var body: some View {
        ObiInk.recess.opacity(reduced || slot?.layer.active == false ? 0 : motion.depth).ignoresSafeArea()
    }
}

/// 「更多」首页的入口和各项计数，只在账本变化时重算。
struct MoreSummary: View {
    let model: LedgerModel
    let modules: LedgerModules
    @Binding var appearance: Int
    let open: (MoreDestination) -> Void

    var body: some View {
        let doc = ReserveLedger(model.snapshot)
        let waiting = [doc.wanted.isEmpty ? nil : "想要 \(doc.wanted.count)",
                       doc.activeCount == 0 ? nil : "委托 \(doc.activeCount) 人"].compactMap { $0 }
        let sales = model.snapshot.sales.map(Sale.init).count { $0.status == "complete" }
        let count = model.snapshot.records.map(Record.init).count { $0.collected }
        MoreRows(trading: modules.trading, ledger: modules.acquisition || modules.trading,
                 inventory: "\(count) 张", sales: sales > 0 ? "\(sales) 笔" : "",
                 waiting: waiting.joined(separator: " · "), local: model.isLocalSample,
                 appearance: $appearance, open: open)
            .obiTitle("更多")
    }
}
