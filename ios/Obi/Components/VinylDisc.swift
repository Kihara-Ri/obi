// 登录页和开屏的唱片。唱片纹理和中心标签一次布局，旋转交给 Core Animation，读取账本时不等 SwiftUI 的逐帧刷新。
import SwiftUI
import UIKit

struct VinylDisc: View {
    var spinning = false
    var shadow = true
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            VinylRotor(spinning: spinning && !reduced, dark: scheme == .dark)
                .frame(width: side, height: side)
                .shadow(color: shadow ? ObiInk.shadowInk : .clear, radius: side * 0.09, y: side * 0.06)
        }
        .accessibilityHidden(true)
    }
}

private struct VinylRotor: UIViewRepresentable {
    let spinning: Bool
    let dark: Bool

    func makeUIView(context: Context) -> VinylRotorView { VinylRotorView() }
    func updateUIView(_ view: VinylRotorView, context: Context) {
        view.configure(spinning: spinning, dark: dark)
    }
}

/// 固定纹理及标签，旋转仅更新合成层的 transform。即使主线程处理首屏列表，系统合成器也能继续旋转。
final class VinylRotorView: UIView {
    static let duration: CFTimeInterval = 1.8
    static let rotationKey = "obi.vinyl.rotation"
    let rotor = CALayer()
    private let rings = CAShapeLayer()
    private let shine = CAGradientLayer()
    private let rim = CAShapeLayer()
    private let label = CAShapeLayer()
    private let labelMark = CAShapeLayer()
    private let hole = CAShapeLayer()
    private var dark = false
    private var drawingSize: CGSize = .zero

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        rotor.backgroundColor = UIColor(ObiInk.fixed(0x030303ff)).cgColor
        rotor.masksToBounds = true
        rings.strokeColor = UIColor(ObiInk.fixed(0x111111ff)).cgColor
        rings.fillColor = UIColor.clear.cgColor
        rings.lineWidth = 2
        rim.strokeColor = UIColor(ObiInk.fixed(0x1f1f1fff)).cgColor
        rim.fillColor = UIColor.clear.cgColor
        rim.lineWidth = 1
        shine.type = .conic
        shine.startPoint = CGPoint(x: 0.5, y: 0.5)
        shine.endPoint = CGPoint(x: 1, y: 0.5)
        let clear = UIColor.clear.cgColor
        let glint = UIColor(ObiInk.fixed(0xffffff35)).cgColor
        shine.colors = [clear, glint, clear, clear, glint, clear, clear]
        labelMark.strokeColor = UIColor.black.withAlphaComponent(0.75).cgColor
        labelMark.fillColor = UIColor.clear.cgColor
        labelMark.lineCap = .round
        layer.addSublayer(rotor)
        [rings, shine, rim, label, labelMark, hole].forEach(rotor.addSublayer)
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(spinning: Bool, dark: Bool) {
        if self.dark != dark {
            self.dark = dark
            updateColors()
        }
        if spinning {
            guard rotor.animation(forKey: Self.rotationKey) == nil else { return }
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = 2 * Double.pi
            spin.duration = Self.duration
            spin.repeatCount = .infinity
            spin.timingFunction = CAMediaTimingFunction(name: .linear)
            // 同一单调时钟保证整片与退场两半的初始角度一致，不因重建从零开始。
            let time = CACurrentMediaTime()
            spin.beginTime = rotor.convertTime(time, from: nil) - time.truncatingRemainder(dividingBy: Self.duration)
            rotor.add(spin, forKey: Self.rotationKey)
        } else {
            rotor.removeAnimation(forKey: Self.rotationKey)
        }
    }

    private func updateColors() {
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        label.fillColor = UIColor(ObiInk.yellow).resolvedColor(with: traits).cgColor
        hole.fillColor = UIColor(ObiInk.vinylHole).resolvedColor(with: traits).cgColor
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        guard side > 0 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        rotor.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        rotor.position = CGPoint(x: bounds.midX, y: bounds.midY)
        rotor.cornerRadius = side / 2
        defer { CATransaction.commit() }
        // 呼吸只改变外层 transform；纹理只在唱片实际尺寸变化时重建。
        guard drawingSize != rotor.bounds.size else { return }
        drawingSize = rotor.bounds.size
        let center = side / 2
        let rect = rotor.bounds
        for part in [rings, shine, rim, label, labelMark, hole] { part.frame = rect }
        let grooves = CGMutablePath()
        for radius in stride(from: CGFloat(3.5), to: center, by: 5) {
            grooves.addEllipse(in: CGRect(x: center - radius, y: center - radius, width: radius * 2, height: radius * 2))
        }
        rings.path = grooves
        rim.path = CGPath(ellipseIn: rect.insetBy(dx: 0.5, dy: 0.5), transform: nil)
        func circle(_ fraction: CGFloat) -> CGPath {
            let radius = side * fraction / 2
            return CGPath(ellipseIn: CGRect(x: center - radius, y: center - radius, width: radius * 2, height: radius * 2), transform: nil)
        }
        label.path = circle(0.38)
        hole.path = circle(0.056)
        // 极简的唱片标签印记提供可见旋转参照，不再只转几乎看不见的反光。
        let mark = CGMutablePath()
        mark.move(to: CGPoint(x: center - side * 0.056, y: center - side * 0.105))
        mark.addLine(to: CGPoint(x: center + side * 0.056, y: center - side * 0.105))
        labelMark.path = mark
        labelMark.lineWidth = max(1.4, side * 0.023)
    }
}
