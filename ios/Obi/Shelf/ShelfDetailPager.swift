// 仅在详情封面或标题区域横滑换张，避开左缘返回、照片横滚和编辑表单。
import ObiCore
import ObiSync
import SwiftUI

struct ShelfDetailPager: View {
    let route: ShelfZoom
    let model: LedgerModel
    let covers: CoverLoader?
    let namespace: Namespace.ID
    @State private var viewed: CopyLink?
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var active: CopyLink { viewed ?? route.copy }
    private var source: CoverPlace { CoverPlace(copy: active, place: route.place) }
    /// 只有一张时不接管横滑。
    private var swipe: ((Int) -> Void)? { route.order.count > 1 ? { step($0) } : nil }

    var body: some View {
        let detail = CopyDetailView(id: active, model: model, covers: covers, stepShelfCopy: swipe)
            .id(active).transition(.opacity)
        if reduced {
            detail
        } else {
            detail.navigationTransition(.zoom(sourceID: source, in: namespace))
        }
    }

    private func step(_ direction: Int) {
        guard let index = route.order.firstIndex(of: active) else { return }
        let remaining = Set(model.snapshot.records.compactMap { row -> CopyLink? in
            let record = Record(row)
            guard record.status == .domestic || record.status == .overseas else { return nil }
            return record.id.map(CopyLink.init)
        })
        var next = index + direction
        while route.order.indices.contains(next) {
            if remaining.contains(route.order[next]) {
                ObiHaptics.tick()
                withAnimation(reduced ? nil : LedgerMotion.fade) { viewed = route.order[next] }
                return
            }
            next += direction
        }
    }
}

struct ShelfSwipeHeader: ViewModifier {
    let step: ((Int) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @GestureState private var offset: CGFloat = 0

    static func horizontal(start: CGFloat, movement: CGSize) -> Bool {
        start >= 36 && abs(movement.width) > abs(movement.height) * 1.5
    }

    func body(content: Content) -> some View {
        if let step {
            content.contentShape(Rectangle())
                .offset(x: reduced ? 0 : offset)
                .simultaneousGesture(DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .updating($offset) { value, x, _ in
                        guard Self.horizontal(start: value.startLocation.x, movement: value.translation) else { return }
                        x = max(-52, min(52, value.translation.width * 0.4))
                    }
                    .onEnded { value in
                        guard Self.horizontal(start: value.startLocation.x, movement: value.translation),
                              abs(value.translation.width) >= 56 else { return }
                        step(value.translation.width < 0 ? 1 : -1)
                    })
                .animation(reduced || offset != 0 ? nil : LedgerMotion.slide, value: offset)
                .accessibilityAction(named: "上一张") { step(-1) }
                .accessibilityAction(named: "下一张") { step(1) }
        } else { content }
    }
}
