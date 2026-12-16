// 对照 useShelfFlip.ts：按副本配对列表和卡片的可见封面，飞行图层位于列表裁切之外。
import SwiftUI

struct ShelfFrame: Equatable, Identifiable {
    let id: String
    let cover: String?
    let display: ShelfDisplay
    let frame: CGRect
}

private struct ShelfFrames: PreferenceKey {
    static var defaultValue: [ShelfFrame] { [] }
    static func reduce(value: inout [ShelfFrame], nextValue: () -> [ShelfFrame]) { value += nextValue() }
}

extension EnvironmentValues {
    @Entry var movingShelfCovers: Set<String> = []
}

struct ShelfCoverFrame: ViewModifier {
    let id: String?
    let cover: String?
    let display: ShelfDisplay
    @Environment(\.movingShelfCovers) private var moving

    func body(content: Content) -> some View {
        content.opacity(id.map(moving.contains) == true ? 0 : 1)
            .animation(nil, value: moving)
            .background {
                if let id {
                    GeometryReader { proxy in
                        Color.clear.preference(key: ShelfFrames.self, value: [
                            ShelfFrame(id: id, cover: cover, display: display, frame: proxy.frame(in: .global))
                        ])
                    }
                }
            }
    }
}

struct ShelfMove: Identifiable {
    let from, to: ShelfFrame
    var id: String { to.id }
    static func pair(_ before: [ShelfFrame], _ after: [ShelfFrame], viewport: CGRect) -> [Self] {
        let nearby = viewport.insetBy(dx: 0, dy: -120)
        var sources: [String: ShelfFrame] = [:]
        for item in before where nearby.intersects(item.frame) && sources.count < 48 {
            sources[item.id] = item
        }
        return after.compactMap { target in
            guard nearby.intersects(target.frame), let source = sources.removeValue(forKey: target.id),
                  source.display != target.display, source.cover == target.cover else { return nil }
            return Self(from: source, to: target)
        }
    }
}

private final class ShelfSnapshot {
    var frames: [ShelfFrame] = []
}

struct ShelfFlip: ViewModifier {
    let display: ShelfDisplay
    let covers: CoverLoader?
    let synced: Date?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var snapshot = ShelfSnapshot()
    @State private var moves: [ShelfMove] = []
    @State private var generation = 0

    func body(content: Content) -> some View {
        content.environment(\.movingShelfCovers, Set(moves.map(\.id)))
            .overlayPreferenceValue(ShelfFrames.self) { positions in
                GeometryReader { proxy in
                    let viewport = proxy.frame(in: .global)
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        ForEach(moves) { move in
                            FlyingShelfCover(move: move, viewport: viewport, covers: covers, synced: synced)
                        }
                    }
                    .id(generation)
                    .onChange(of: positions, initial: true) { _, value in
                        let current = value.filter { $0.display == display }
                        guard !current.isEmpty else { return }
                        if !reduced && snapshot.frames.first?.display == display.other {
                            moves = ShelfMove.pair(snapshot.frames, current, viewport: viewport)
                            generation += 1
                        }
                        snapshot.frames = current
                    }
                }.clipped().allowsHitTesting(false).accessibilityHidden(true)
            }
            .task(id: generation) {
                guard !moves.isEmpty else { return }
                do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
                moves = []
            }
            .onChange(of: reduced) { moves = [] }
            .onChange(of: display) { _, next in
                if moves.first?.to.display != next { moves = [] }
            }
    }
}

private struct FlyingShelfCover: View {
    let move: ShelfMove
    let viewport: CGRect
    let covers: CoverLoader?
    let synced: Date?
    @State private var arrived = false
    var body: some View {
        let point = arrived ? move.to : move.from
        ArtworkView(source: point.cover.map(ArtworkReference.cover), label: "封面", loader: covers,
                    lastSynced: synced, side: point.frame.width, radius: point.display == .list ? 8 : 0, fillSquare: true)
            .position(x: point.frame.midX - viewport.minX, y: point.frame.midY - viewport.minY)
            .onAppear {
                withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.42)) { arrived = true }
            }
    }
}

// 与 TabPanel 一致，只移动结果，不移动搜索、统计和地区切换条。
struct ShelfRegionMotion: ViewModifier {
    let overseas: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    func body(content: Content) -> some View {
        content.transition(reduced ? .opacity :
            .asymmetric(insertion: .offset(x: overseas ? 18 : -18).combined(with: .opacity)
                .animation(LedgerMotion.slide), removal: .opacity))
    }
}
