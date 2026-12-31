// 捏合只改变展示舞台的封面大小；胶片吸附到最近的中心位置，首尾也可居中。
import SwiftUI

// 手动胶片让滚动、缩略图和密度变化共用同一副本标识，避免按旧尺寸换算偏移。
struct ManualFilm: View {
    let stage: GalleryStage
    let size: CGFloat
    let gap: CGFloat
    private var center: Binding<CopyLink?> {
        Binding(get: { stage.entries[stage.index].id }, set: { id in
            // 直接接收滚动系统选中的副本，避免结束回调早于最后一次位置更新。
            guard let id, id != stage.selection, stage.entries.contains(where: { $0.id == id }) else { return }
            ObiHaptics.scrub()
            stage.selection = id
        })
    }

    static func margin(width: CGFloat, size: CGFloat) -> CGFloat {
        max(0, (width - size) / 2)
    }

    var body: some View {
        GeometryReader { area in
            ScrollView(.horizontal) {
                LazyHStack(spacing: gap) {
                    ForEach(Array(stage.entries.enumerated()), id: \.element.id) { index, entry in
                        Button { stage.open(index) } label: { stage.art(entry, size) }
                            .buttonStyle(.plain)
                    }
                }.scrollTargetLayout()
            }
            .contentMargins(.horizontal, Self.margin(width: area.size.width, size: size), for: .scrollContent)
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .scrollTargetBehavior(.viewAligned(anchor: .center))
            .scrollPosition(id: center, anchor: .center)
        }
    }
}

struct GallerySizing: ViewModifier {
    let stage: GalleryStage
    @Environment(\.accessibilityReduceMotion) private var reduced
    @GestureState private var factor: CGFloat = 1
    @GestureState private var anchor = UnitPoint.center

    static func density(_ current: Int, scale: CGFloat) -> Int {
        min(2, max(0, current + (scale >= 1.18 ? 1 : scale <= 0.84 ? -1 : 0)))
    }

    func body(content: Content) -> some View {
        content
            .id(stage.options.density)
            .transition(.opacity)
            .scaleEffect(reduced ? 1 : factor, anchor: anchor)
            .animation(reduced || factor != 1 ? nil : LedgerMotion.slide, value: factor)
            .clipped()
            .simultaneousGesture(MagnifyGesture()
                .updating($factor) { value, scale, _ in scale = max(0.76, min(1.35, value.magnification)) }
                .updating($anchor) { value, point, _ in point = value.startAnchor }
                .onEnded { value in
                    let old = stage.options.density
                    let next = Self.density(old, scale: value.magnification)
                    guard next != old else { return }
                    ObiHaptics.tick()
                    withAnimation(reduced ? nil : LedgerMotion.slide) { stage.options.density = next }
                })
    }
}
