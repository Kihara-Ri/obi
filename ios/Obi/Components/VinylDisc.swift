// 登录页和开屏的唱片，对照 web/src/components/ui/Splash/Splash.css 的 .vinyl。连接时高光转动。
import SwiftUI

struct VinylDisc: View {
    var spinning = false
    var shadow = true
    @Environment(\.accessibilityReduceMotion) private var reduced

    private static let base = ObiInk.pair(0x030303ff, 0x030303ff)
    private static let ring = ObiInk.pair(0x111111ff, 0x111111ff)
    private static let rim = ObiInk.pair(0x1f1f1fff, 0x1f1f1fff)
    private static let shine = ObiInk.pair(0xffffff1f, 0xffffff1f)
    private static let clear = ObiInk.pair(0xffffff00, 0xffffff00)
    private static let hole = ObiInk.pair(0xffffffff, 0x0e1014ff)

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().fill(Self.base)
                Canvas { context, size in
                    for radius in stride(from: 3.5, to: size.width / 2, by: 5) {
                        let box = CGRect(x: size.width / 2 - radius, y: size.height / 2 - radius, width: radius * 2, height: radius * 2)
                        context.stroke(Path(ellipseIn: box), with: .color(Self.ring), lineWidth: 2)
                    }
                }
                TimelineView(.animation(paused: !spinning || reduced)) { time in
                    Circle().fill(AngularGradient(
                        colors: [Self.clear, Self.shine, Self.clear, Self.clear, Self.shine, Self.clear, Self.clear], center: .center))
                        .rotationEffect(.degrees(time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) * 200))
                }
                Circle().strokeBorder(Self.rim)
                Circle().fill(ObiInk.yellow).frame(width: side * 0.38, height: side * 0.38)
                Circle().fill(Self.hole).frame(width: side * 0.056, height: side * 0.056)
            }
            .frame(width: side, height: side)
            .shadow(color: shadow ? ObiInk.shadowInk : .clear, radius: side * 0.09, y: side * 0.06)
        }
        .accessibilityHidden(true)
    }
}
