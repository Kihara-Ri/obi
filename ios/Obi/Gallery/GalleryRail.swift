// 四种中心轨道与三列等距墙，按中心附近的窗口渲染，拖动直接改变轨道位置。
import SwiftUI

struct GalleryRail: View {
    let stage: GalleryStage
    @State private var drag: Double?
    @State private var origin: Double?
    @State private var cursor: Double?
    @State private var velocity = 0.0
    @State private var initialTurn = true
    private var looping: Bool { iso || stage.playing && stage.entries.count > 1 }
    private var location: Double { cursor ?? Double(stage.index) }
    @Environment(\.scenePhase) private var phase
    private var cruise: Bool { stage.playing && !stage.suspended && drag == nil }

    @Environment(\.accessibilityReduceMotion) private var reduced

    private var mode: GalleryMode { stage.options.mode }
    private var iso: Bool { mode == .isometric }
    private var crate: Bool { mode == .crate }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width, height = proxy.size.height
            let side = min(width * (iso ? [0.206, 0.272, 0.326][stage.options.density] : crate ? 0.68 : mode == .ring ? 0.42 : 0.48), height * 0.56)
            let position = drag ?? location
            let n = stage.entries.count
            let center = Int(position.rounded())
            let span = iso ? 18 : 4
            let loop = looping
            let first = loop ? center - span : max(0, center - span)
            let last = loop ? center + span : min(center + span, n - 1)
            ZStack {
                if mode == .ring {
                    Ellipse().fill(ObiInk.recess.gradient)
                        .frame(width: width * 0.95, height: side * 0.64)
                        .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
                        .offset(y: side * 0.33).zIndex(-100)
                }
                if crate {
                    RoundedRectangle(cornerRadius: 12).fill(ObiInk.wood)
                        .frame(width: side * 1.15, height: side * 0.94).offset(y: side * 0.08).zIndex(-100)
                }
                ForEach(first..<max(first, last + 1), id: \.self) { slot in
                    let index = ((slot % n) + n) % n
                    let distance = Double(slot) - position
                    let pose = OrbitPose(mode, distance)
                    Button {
                        if iso || stage.index == index { stage.open(index) } else { ObiHaptics.tick(); stage.pick(index) }
                    } label: {
                        stage.art(stage.entries[index], side)
                            .overlay { if mode == .ring { Color.black.opacity(min(0.48, abs(distance) * 0.14)) } }
                            .background(alignment: .bottom) {
                                if mode == .flow {
                                    stage.art(stage.entries[index], side).scaleEffect(y: -1)
                                        .mask(LinearGradient(colors: [.black.opacity(0.22), .clear, .clear], startPoint: .top, endPoint: .bottom))
                                        .offset(y: side + 3)
                                }
                            }
                    }
                        .buttonStyle(.plain)
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 5)
                        .modifier(RailTransform(mode: mode, slot: slot, side: side, position: position))
                        .zIndex(iso ? Double(slot) : pose.z)
                        .allowsHitTesting(iso || pose.opacity > 0.1)
                        .accessibilityHidden(!iso && index != stage.index)
                }
                if crate {
                    RoundedRectangle(cornerRadius: 6).fill(ObiInk.wood)
                        .frame(width: side * 1.15, height: side * 0.31)
                        .overlay { Capsule().fill(.black.opacity(0.6)).frame(width: side * 0.32, height: 14) }
                        .shadow(radius: 6).offset(y: side * 0.54).zIndex(10).allowsHitTesting(false)
                }
            }
            .frame(width: width, height: height).clipped().contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 6).onChanged { value in
                if origin == nil { origin = location; velocity = 0 }
                drag = bound((origin ?? location) + delta(value.translation, side), n)
            }.onEnded { value in
                let point = drag ?? location
                let limit = crate ? 1.8 : 10.0
                let speed = max(-limit, min(limit, delta(value.velocity, side)))
                drag = nil
                origin = nil
                cursor = point
                if iso {
                    velocity = reduced ? 0 : speed
                    commit(point)
                } else {
                    let target = bound((point + speed / 5.8).rounded(), n)
                    ObiHaptics.selection(from: stage.index, to: wrapped(target), emit: ObiHaptics.scrub)
                    move(target)
                }
            })
            .onChange(of: stage.entries.map(\.id)) { cursor = nil; drag = nil; origin = nil; velocity = 0 }
            .onChange(of: stage.index) { _, index in
                if wrapped(location) != index {
                    velocity = 0
                    let target = looping ? nearest(index, from: location) : Double(index)
                    withAnimation(reduced ? nil : LedgerMotion.slide) { cursor = target }
                }
            }
            .onChange(of: stage.playing) { _, on in
                initialTurn = on
                if !looping { cursor = nil }
            }
            .task(id: "\(cruise)-\(stage.options.pace)-\(stage.interaction)-\(stage.entries.count)") {
                guard !iso, cruise else { return }
                while !Task.isCancelled {
                    let wait = initialTurn ? 0.6 : stage.options.interval
                    initialTurn = false
                    do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                    move(location.rounded() + 1)
                }
            }
            .task(id: "\(iso)-\(phase)-\(reduced)-\(stage.blocked)-\(cruise)-\(stage.suspended)-\(velocity != 0)-\(stage.options.pace)") {
                guard iso, !stage.blocked, !reduced, phase == .active, stage.entries.count > 1 else { return }
                var ramp = CruiseSpeed()
                var time = CACurrentMediaTime()
                while !Task.isCancelled, cruise || velocity != 0 {
                    do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                    let now = CACurrentMediaTime(), dt = min(0.08, now - time)
                    time = now
                    let decay = exp(-5.8 * dt)
                    let speed = ramp.advance(cruise ? 3 / stage.options.interval : 0, seconds: dt)
                    cursor = location + speed * dt + velocity * (1 - decay) / 5.8
                    velocity = abs(velocity * decay) < 0.045 ? 0 : velocity * decay
                    commit(location)
                }
            }
        }
    }

    private func delta(_ value: CGSize, _ side: Double) -> Double {
        iso ? -(value.width + value.height) * 1.5 / max(1, side * 0.94) :
            crate ? value.height / max(150, side * 0.65) : -value.width / max(80, side * 0.58)
    }
    private func bound(_ point: Double, _ n: Int) -> Double {
        looping ? point : min(Double(n - 1), max(0, point))
    }
    private func wrapped(_ point: Double) -> Int {
        let n = max(1, stage.entries.count)
        return (Int(point.rounded()) % n + n) % n
    }
    private func nearest(_ index: Int, from point: Double) -> Double {
        let n = Double(max(1, stage.entries.count))
        return Double(index) + ((point - Double(index)) / n).rounded() * n
    }
    private func commit(_ point: Double) {
        let i = wrapped(point)
        if i != stage.index { stage.pick(i) }
    }
    private func move(_ point: Double) {
        withAnimation(reduced ? nil : .spring(duration: 0.38, bounce: 0)) {
            cursor = point
            commit(point)
        }
    }
}

private struct RailTransform: Animatable, ViewModifier {
    let mode: GalleryMode
    let slot: Int
    let side: CGFloat
    nonisolated var position: Double
    nonisolated var animatableData: Double {
        get { position }
        set { position = newValue }
    }
    @ViewBuilder func body(content: Content) -> some View {
        if mode == .isometric {
            let lane = (slot % 3 + 3) % 3
            let cross = Double(lane - 1) * side * 0.82
            let along = ((Double(slot - lane) - position) / 3 + (lane == 1 ? 0.5 : 0)) * side * 0.94
            content.rotationEffect(.degrees(-35)).rotation3DEffect(.degrees(30), axis: (1, 0, 0), perspective: 0).offset(x: along + cross, y: along - cross)
        } else {
            let pose = OrbitPose(mode, Double(slot) - position)
            let perspective = 1050 / (1050 - side * pose.z)
            content
                .rotation3DEffect(.degrees(pose.pitch), axis: (1, 0, 0), perspective: side / 1050)
                .rotation3DEffect(.degrees(pose.yaw), axis: (0, 1, 0), perspective: side / 1050)
                .rotationEffect(.degrees(pose.roll)).scaleEffect(pose.scale * perspective)
                .offset(x: side * pose.x * perspective, y: side * pose.y * perspective)
                .opacity(pose.opacity)
        }
    }
}
