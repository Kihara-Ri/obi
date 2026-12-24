// 对照 useShelfFlip.ts：按副本配对列表和卡片的可见封面，飞行图层位于列表裁切之外。
import SwiftUI

struct ShelfFrame: Equatable, Identifiable {
    let id: String
    let cover: String?
    let display: ShelfDisplay
    let frame: CGRect
}

/// 可见封面的位置表。滚动时位置每帧都变，只记下来，不触发界面更新，切换视图时才读取。
@MainActor final class ShelfPositions {
    private var frames: [String: ShelfFrame] = [:]
    private var before: [ShelfFrame] = []
    private var display: ShelfDisplay?
    var arrived: (() -> Void)?
    var viewport = CGRect.zero

    /// 切换视图时留下旧位置。须在新封面布局之前调用。
    func turn(to next: ShelfDisplay) {
        guard next != display else { return }
        before = display == nil ? [] : Array(frames.values)
        frames = [:]
        display = next
    }

    func put(_ item: ShelfFrame) {
        guard item.display == display else { return }
        frames[item.id] = item
        if !before.isEmpty { arrived?() }
    }

    func remove(_ id: String, _ from: ShelfDisplay) {
        if from == display { frames[id] = nil }
    }

    func takeMoves() -> [ShelfMove] {
        defer { before = [] }
        return ShelfMove.pair(before, Array(frames.values), viewport: viewport)
    }
}

extension EnvironmentValues {
    @Entry var movingShelfCovers: Set<String> = []
    @Entry var shelfPositions: ShelfPositions? = nil
}

struct ShelfCoverFrame: ViewModifier {
    let id: String?
    let cover: String?
    let display: ShelfDisplay
    @Environment(\.movingShelfCovers) private var moving
    @Environment(\.shelfPositions) private var positions
    @State private var last = LastFrame()

    func body(content: Content) -> some View {
        content.opacity(id.map(moving.contains) == true ? 0 : 1)
            .animation(nil, value: moving)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                last.value = frame
                put(frame)
            }
            // 从详情返回时位置没变，不会再触发上面的记录。
            .onAppear { if let frame = last.value { put(frame) } }
            .onDisappear { if let id { positions?.remove(id, display) } }
    }

    private func put(_ frame: CGRect) {
        if let id { positions?.put(ShelfFrame(id: id, cover: cover, display: display, frame: frame)) }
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

struct ShelfFlip: ViewModifier {
    let display: ShelfDisplay
    let covers: CoverLoader?
    let synced: Date?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var positions = ShelfPositions()
    @State private var viewport = CGRect.zero
    @State private var moves: [ShelfMove] = []
    @State private var generation = 0

    func body(content: Content) -> some View {
        let _ = positions.turn(to: display)
        content.environment(\.movingShelfCovers, Set(moves.map(\.id)))
            .environment(\.shelfPositions, positions)
            .overlay {
                ZStack(alignment: .topLeading) {
                    Color.clear
                    ForEach(moves) { move in
                        FlyingShelfCover(move: move, viewport: viewport, covers: covers, synced: synced)
                    }
                }
                .id(generation).clipped().allowsHitTesting(false).accessibilityHidden(true)
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { positions.viewport = $0 }
            .onAppear { positions.arrived = arrive }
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

    // 等同一轮布局里的封面都报完位置再配对。
    private func arrive() {
        positions.arrived = nil
        Task { @MainActor in
            let next = positions.takeMoves()
            positions.arrived = arrive
            guard !UIAccessibility.isReduceMotionEnabled, !next.isEmpty else { return }
            viewport = positions.viewport
            moves = next
            generation += 1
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
