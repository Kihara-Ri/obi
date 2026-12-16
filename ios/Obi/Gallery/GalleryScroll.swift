// 对照 useGalleryRoaming 与 gallery-motion.ts。按显示帧推进，触摸时交还原生滚动。
import SwiftUI

struct CruiseSpeed {
    private var from = 0.0, elapsed = 0.0
    private(set) var target = 0.0
    private(set) var value = 0.0

    mutating func advance(_ next: Double, seconds: Double) -> Double {
        if next != target { from = value; target = next; elapsed = 0 }
        elapsed += seconds
        let t = min(1, elapsed / (next == 0 ? 0.35 : 0.5))
        value = target + (from - target) * pow(1 - t, 3)
        return value
    }

    static func wrap(_ x: Double, period: Double) -> Double {
        guard period > 0 else { return 0 }
        return x - floor(x / period) * period
    }
}

// 此视图位于 ScrollView 的内容内部，只驱动自身所属的滚动窗口。
struct GalleryScroll: UIViewRepresentable {
    var horizontal: Bool
    var copies: Int
    var pitch: CGFloat
    var speed: CGFloat
    var suspended: Bool
    var onPosition: (CGFloat) -> Void
    var onStop: () -> Void

    func makeUIView(context: Context) -> Driver { Driver() }
    func updateUIView(_ view: Driver, context: Context) { view.configure(self) }
    static func dismantleUIView(_ view: Driver, coordinator: ()) { view.stop() }

    final class Driver: UIView {
        private var config: GalleryScroll?
        private weak var scroll: UIScrollView?
        private var link: CADisplayLink?
        private var last = 0.0, resume = 0.0
        private var ramp = CruiseSpeed()
        private var offset: CGFloat?
        private var reported: Int?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { stop(); scroll = nil } else if let config { configure(config) }
        }

        func configure(_ new: GalleryScroll) {
            isUserInteractionEnabled = false
            if new.horizontal != config?.horizontal || new.pitch != config?.pitch { offset = nil }
            config = new
            guard window != nil, !new.suspended, new.copies > 1 else { stop(); return }
            if link == nil {
                let display = CADisplayLink(target: self, selector: #selector(frameTick))
                display.add(to: .main, forMode: .common)
                link = display
            }
        }

        func stop() {
            link?.invalidate()
            link = nil
            last = 0
            offset = nil
            ramp = CruiseSpeed()
            reported = nil
        }

        @objc private func frameTick(_ display: CADisplayLink) {
            guard let config else { return }
            if scroll == nil {
                var ancestor = superview
                while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
                scroll = ancestor as? UIScrollView
            }
            guard let scroll else { return }
            let now = display.timestamp
            let dt = last == 0 ? 0 : min(now - last, 0.08)
            last = now
            let x = config.horizontal
            let raw = x ? scroll.contentOffset.x : scroll.contentOffset.y
            let period = (x ? scroll.contentSize.width : scroll.contentSize.height) / Double(config.copies)
            guard period > 0 else { return }
            if scroll.isTracking || scroll.isDragging || scroll.isDecelerating || scroll.isScrollAnimating {
                offset = nil
                ramp = CruiseSpeed()
                resume = now + 3
                return
            }
            let origin = offset.flatMap { abs($0 - raw) < 1 ? $0 : nil } ?? raw
            let velocity = ramp.advance(now < resume ? 0 : config.speed, seconds: dt)
            let current = CruiseSpeed.wrap(origin + velocity * dt, period: period)
            offset = current
            if abs(raw - current) > 0.001 {
                if x { scroll.contentOffset.x = current } else { scroll.contentOffset.y = current }
            }
            let index = Int((current / max(1, config.pitch)).rounded())
            if reported != index {
                reported = index
                config.onPosition(current)
            }
            if config.speed == 0 && velocity == 0 {
                stop()
                config.onStop()
            }
        }
    }
}
