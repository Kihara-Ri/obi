// 点开专辑时，封面从列表飞到详情封面的位置，对照 web/src/core/cover-fly.ts。返回由系统缩回列表封面。
import SwiftUI
import UIKit

/// 一张可以起飞的封面。同一副本可能同时在几处出现，用 place 区分。
struct CoverPlace: Hashable {
    let copy: CopyLink
    let place: String
}

@MainActor @Observable final class CoverFlight {
    struct Trip: Identifiable {
        let id = UUID()
        let copy: CopyLink
        let image: UIImage
        let from: CGRect
        let radius: CGFloat
        var to: CGRect?
    }

    private(set) var trip: Trip?
    @ObservationIgnored weak var covers: CoverLoader?
    @ObservationIgnored private var sources: [CoverPlace: LastFrame] = [:]

    func add(_ key: CoverPlace, _ frame: LastFrame) { sources[key] = frame }
    func remove(_ key: CoverPlace, _ frame: LastFrame) { if sources[key] === frame { sources[key] = nil } }

    /// 没有封面、封面还没载入或不在屏幕上或减少动态效果时不飞，页面照常打开。
    func takeOff(_ key: CoverPlace, cover: String?, radius: CGFloat = 8) {
        guard !UIAccessibility.isReduceMotionEnabled, let cover, !cover.isEmpty,
              let image = covers?.cachedImage(for: .cover(cover)) ?? covers?.cachedArtwork(cover),
              let from = sources[key]?.value, from.width > 0, from.maxY > 0 else { return }
        let next = Trip(copy: key.copy, image: image, from: from, radius: radius)
        trip = next
        // 详情里一直没有封面可落时也会收起，不停在半空。
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.finish(next.id)
        }
    }

    /// 详情封面报告终点，返回这次飞行是否还在进行。
    func land(_ copy: CopyLink, at frame: CGRect) -> Bool {
        guard trip?.copy == copy else { return false }
        if trip?.to != frame { trip?.to = frame }
        return true
    }

    func finish(_ id: UUID) { if trip?.id == id { trip = nil } }
    func cancel(_ copy: CopyLink) { if trip?.copy == copy { trip = nil } }
}

extension EnvironmentValues {
    @Entry var coverFlight: CoverFlight? = nil
}

/// 详情里的封面：飞行期间让出位置，落地后显示。
struct CoverLanding: ViewModifier {
    let copy: CopyLink?
    @Environment(\.coverFlight) private var flight

    func body(content: Content) -> some View {
        content
            .opacity(copy != nil && flight?.trip?.copy == copy ? 0 : 1)
            .background {
                if let copy, flight != nil { PageFrame { flight?.land(copy, at: $0) ?? false } }
            }
            .onDisappear { if let copy { flight?.cancel(copy) } }
    }
}

/// 量详情封面在整页里的位置。系统转场会缩放整页，用屏幕坐标量到的是半路上的位置，
/// 所以换算到页面控制器自己的坐标。顶部留白会晚几帧生效，飞行期间逐帧重量。
private struct PageFrame: UIViewRepresentable {
    /// 返回是否还要继续量。
    let report: (CGRect) -> Bool

    func makeUIView(context: Context) -> Probe { Probe(report: report) }
    func updateUIView(_ view: Probe, context: Context) { view.report = report }
    static func dismantleUIView(_ view: Probe, coordinator: ()) { view.stop() }

    final class Probe: UIView {
        var report: (CGRect) -> Bool
        private var link: CADisplayLink?

        init(report: @escaping (CGRect) -> Bool) { self.report = report; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            stop()
            guard window != nil else { return }
            link = CADisplayLink(target: self, selector: #selector(measure))
            link?.add(to: .main, forMode: .common)
        }

        func stop() { link?.invalidate(); link = nil }

        @objc private func measure() {
            var next = self.next
            while let current = next, !(current is UIViewController) { next = current.next }
            guard let page = (next as? UIViewController)?.view, bounds.width > 0 else { return }
            if !report(convert(bounds, to: page)) { stop() }
        }
    }
}

/// 盖在导航栈上方的飞行图层。用系统动画层播放：首次打开详情要在主线程搭页面，
/// SwiftUI 的动画会跟着停住再跳到终点。
struct CoverFlightLayer: UIViewRepresentable {
    let flight: CoverFlight

    func makeUIView(context: Context) -> CoverFlightView { CoverFlightView() }
    func updateUIView(_ view: CoverFlightView, context: Context) {
        view.show(flight.trip) { [flight] in flight.finish($0) }
    }
}

final class CoverFlightView: UIView {
    private var id: UUID?
    private var target: CGRect?
    private var cover: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }
    required init?(coder: NSCoder) { nil }

    func show(_ trip: CoverFlight.Trip?, finish: @escaping (UUID) -> Void) {
        guard let trip else { return clear() }
        if id != trip.id {
            clear()
            id = trip.id
            cover = lift(trip)
        }
        guard let to = trip.to, to != target, let cover else { return }
        target = to
        let place = convert(to, from: nil)
        let animator = UIViewPropertyAnimator(duration: 0.48, controlPoint1: CGPoint(x: 0.2, y: 0.8),
                                              controlPoint2: CGPoint(x: 0.3, y: 1)) {
            cover.center = CGPoint(x: place.midX, y: place.midY)
            cover.transform = CGAffineTransform(scaleX: place.width / cover.bounds.width, y: place.height / cover.bounds.height)
            cover.subviews.first?.layer.cornerRadius = 8 * cover.bounds.width / place.width
        }
        // 终点途中改过时，只有最后一段落地才算结束。
        animator.addCompletion { [weak self] _ in if self?.target == to { finish(trip.id) } }
        animator.startAnimation()
    }

    private func lift(_ trip: CoverFlight.Trip) -> UIView {
        let box = UIView(frame: convert(trip.from, from: nil))
        box.layer.shadowColor = UIColor(ObiInk.scrim).cgColor
        box.layer.shadowOpacity = 0.18
        box.layer.shadowRadius = 10
        box.layer.shadowOffset = CGSize(width: 0, height: 4)
        box.layer.shadowPath = UIBezierPath(roundedRect: box.bounds, cornerRadius: 8).cgPath
        let picture = UIImageView(image: trip.image)
        picture.frame = box.bounds
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = trip.radius
        box.addSubview(picture)
        addSubview(box)
        return box
    }

    /// 详情封面同时显示出来，淡出只为盖住交接的那一帧。
    private func clear() {
        id = nil; target = nil
        guard let old = cover else { return }
        cover = nil
        UIView.animate(withDuration: 0.12) { old.alpha = 0 } completion: { _ in old.removeFromSuperview() }
    }
}
