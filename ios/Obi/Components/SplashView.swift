// 开屏，对照 web/src/components/ui/Splash。唱片转动，账本就绪后沿中线裂成两半飞出，主界面从中心露出。
// 与网页不同：账本读得再快也播一次，应用每次冷启动都有。减少动态效果时只淡出。
import SwiftUI

/// 某一时刻的画面，由退场经过的毫秒数算出。数值照 Splash.css。
struct SplashPose: Equatable {
    var split: CGFloat = 0
    var disc: CGFloat = 1
    var discOpacity: CGFloat = 1
    var hole: CGFloat = 0
    var veil: CGFloat = 1
    var text: CGFloat = 1

    static let exit = 720.0

    static func leaving(_ ms: Double, reduced: Bool) -> Self {
        func part(_ delay: Double, _ duration: Double) -> CGFloat { min(1, max(0, (ms - delay) / duration)) }
        if reduced {
            let left = 1 - part(0, 200)
            return Self(discOpacity: left, veil: left, text: left)
        }
        let fly = UnitCurve.bezier(startControlPoint: .init(x: 0.7, y: 0), endControlPoint: .init(x: 0.2, y: 1)).value(at: part(100, 560))
        let open = UnitCurve.bezier(startControlPoint: .init(x: 0.65, y: 0), endControlPoint: .init(x: 0.25, y: 1)).value(at: part(140, 560))
        return Self(split: 0.52 * fly, disc: 1 + 1.2 * fly, discOpacity: 1 - max(0, (fly - 0.4) / 0.6),
                    hole: 1 + 19 * open, veil: 1 - max(0, (open - 0.85) / 0.15), text: 1 - part(0, 180))
    }
}

struct SplashView: View {
    let ready: Bool
    /// 退场开始，主界面同时入场。
    let open: () -> Void
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var system
    @AppStorage("obiAppearance") private var appearance = 0
    @State private var born = Date.now
    @State private var left: Date?
    @State private var slow = false

    var body: some View {
        GeometryReader { screen in
            if let left {
                TimelineView(.animation) { time in
                    let pose = SplashPose.leaving(max(0, time.date.timeIntervalSince(left) * 1000), reduced: reduced)
                    // 退场冻结呼吸尺寸，只有这段短暂的裂片和遮罩需要逐帧计算。
                    let beat = left.timeIntervalSince(born) / 1.5
                    let breath = reduced ? 1 : 1 + 0.03 * (1 - cos(beat * 2 * .pi))
                    let center = CGPoint(x: screen.size.width / 2, y: screen.size.height / 2 - 21)
                    ZStack {
                        veil(pose, center: center)
                        VinylDisc(spinning: !reduced).opacity(pose.split > 0 ? 0 : pose.discOpacity)
                            .frame(width: 76, height: 76).scaleEffect(breath).position(center)
                        if pose.split > 0 {
                            half(.top, pose, breath, screen.size.height).position(center)
                            half(.bottom, pose, breath, screen.size.height).position(center)
                        }
                        Text(slow ? "账本较大，仍在打开…" : "加载中").webSize(13.5).tracking(1.6)
                            .foregroundStyle(ObiInk.muted).contentTransition(.opacity)
                            .opacity(pose.text * (reduced ? 1 : 0.775 - 0.225 * cos(beat * 2 * .pi)))
                            .position(x: center.x, y: center.y + 68)
                    }
                }
            } else {
                SplashWaiting(slow: slow, size: screen.size, reduced: reduced)
            }
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, appearance == 1 ? .light : appearance == 2 ? .dark : system)
        .ledgerAnimation(value: slow)
        .allowsHitTesting(left == nil)
        .accessibilityElement(children: .ignore).accessibilityLabel("加载中")
        .accessibilityHidden(left != nil)
        .task {
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            slow = true
        }
        .task(id: ready) {
            guard ready else { return }
            do {
                // 主界面首次布局较重，等它让出主线程再播，否则动画会丢帧。
                try await Task.sleep(for: .milliseconds(120))
                try await Task.sleep(for: .seconds(max(0, 0.65 - Date.now.timeIntervalSince(born))))
                left = .now
                open()
                try await Task.sleep(for: .milliseconds(reduced ? 220 : SplashPose.exit + 60))
            } catch { return }
            done()
        }
    }

    private enum Side { case top, bottom }

    private func half(_ side: Side, _ pose: SplashPose, _ breath: CGFloat, _ height: CGFloat) -> some View {
        VinylDisc(spinning: true, shadow: false).frame(width: 76, height: 76)
            .mask(alignment: side == .top ? .top : .bottom) { Rectangle().frame(height: 38.25) }
            .scaleEffect(breath * pose.disc)
            .offset(y: (side == .top ? -1 : 1) * pose.split * height)
            .opacity(pose.discOpacity)
    }

    @ViewBuilder private func veil(_ pose: SplashPose, center: CGPoint) -> some View {
        if pose.hole > 0 {
            Canvas { context, size in
                // 中心透明、边缘柔和的孔，随退场放大。
                let edge = Gradient(stops: [.init(color: ObiInk.page.opacity(0), location: 0.75), .init(color: ObiInk.page, location: 1)])
                context.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .radialGradient(edge, center: center, startRadius: 0, endRadius: 40 * pose.hole))
            }.opacity(pose.veil)
        } else {
            ObiInk.page.opacity(pose.veil)
        }
    }
}

/// 等待阶段只让独立图层做合成动画，不逐帧重算整张开屏和账本背景。
private struct SplashWaiting: View {
    let slow: Bool
    let size: CGSize
    let reduced: Bool
    @State private var breathed = false

    var body: some View {
        let center = CGPoint(x: size.width / 2, y: size.height / 2 - 21)
        ZStack {
            ObiInk.page
            VinylDisc(spinning: !reduced)
                .frame(width: 76, height: 76)
                .scaleEffect(!reduced && breathed ? 1.06 : 1)
                .position(center)
            Text(slow ? "账本较大，仍在打开…" : "加载中").webSize(13.5).tracking(1.6)
                .foregroundStyle(ObiInk.muted).contentTransition(.opacity)
                .opacity(reduced || breathed ? 1 : 0.55)
                .position(x: center.x, y: center.y + 68)
        }
        .animation(reduced ? nil : .easeInOut(duration: 0.75).repeatForever(autoreverses: true), value: breathed)
        .onAppear { breathed = true }
    }
}

/// 主界面随开屏退场从略小回到原位。淡入由幕布的孔洞完成，这里不再改透明度。
struct SplashEntrance: ViewModifier {
    static let scale: CGFloat = 0.965
    static let animation = Animation.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.6).delay(0.12)

    let entered: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        content.scaleEffect(entered || reduced ? 1 : Self.scale)
            .animation(reduced ? nil : Self.animation, value: entered)
            .background(ObiInk.page.ignoresSafeArea())
    }
}
