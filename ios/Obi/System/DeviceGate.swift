// 本机界面锁独立于服务器登录。遮罩使用独立窗口，覆盖现有抽屉、相册和全屏详情。
import LocalAuthentication
import SwiftUI

@MainActor @Observable final class DeviceGate {
    static let shared = DeviceGate()
    private static let preference = "obi.deviceLock"
    private(set) var enabled: Bool
    private(set) var locked: Bool
    private(set) var checking = false
    private(set) var active = false
    private(set) var error: String?
    private var context: LAContext?
    private weak var scene: UIWindowScene?
    private var cover: UIWindow?
    private weak var previous: UIWindow?

    init(enabled: Bool = UserDefaults.standard.bool(forKey: "obi.deviceLock")) {
        self.enabled = enabled
        locked = enabled
    }

    func attach(_ scene: UIWindowScene) {
        self.scene = scene
        if locked { hideLedger() }
    }

    func deactivate(background: Bool) {
        active = false
        guard enabled || checking else { return }
        if background {
            context?.invalidate()
            context = nil
            checking = false
            locked = enabled
            error = nil
        }
        if enabled { hideLedger() }
    }

    func activate() {
        active = true
        if locked {
            if !checking && error == nil { authenticate(enabled) }
        } else { revealLedger() }
    }

    func authenticate(_ requested: Bool) {
        guard active, !checking, !locked || requested else { return }
        checking = true
        error = nil
        let auth = LAContext()
        context = auth
        let reason = locked ? "解锁 Obi 账本" : requested ? "开启 Obi 应用锁" : "关闭 Obi 应用锁"
        Task {
            do {
                let passed = try await auth.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
                guard context === auth else { return }
                if passed {
                    enabled = requested
                    UserDefaults.standard.set(requested, forKey: Self.preference)
                    locked = false
                    if active { revealLedger() }
                } else { error = "未通过验证" }
            } catch {
                guard context === auth else { return }
                self.error = "未通过验证，请重试或检查设备密码设置。"
            }
            context = nil
            checking = false
        }
    }

    private func hideLedger() {
        guard cover == nil, let scene else { return }
        previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.backgroundColor = .systemBackground
        window.rootViewController = UIHostingController(rootView: GateCover(gate: self))
        cover = window
        window.makeKeyAndVisible()
    }

    private func revealLedger() {
        guard let cover else { return }
        cover.isHidden = true
        self.cover = nil
        previous?.makeKey()
        previous = nil
    }
}

private struct GateCover: View {
    let gate: DeviceGate
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "opticaldisc.fill").font(.system(size: 68))
            Text("Obi").font(.largeTitle.bold())
            if gate.locked {
                Button("解锁账本", systemImage: "faceid") { gate.authenticate(true) }
                    .buttonStyle(ObiActionStyle(primary: true)).disabled(gate.checking)
                if let error = gate.error { Text(error).font(.footnote).foregroundStyle(ObiInk.muted) }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(ObiInk.text).background(ObiInk.page.ignoresSafeArea())
            .ledgerAnimation(value: gate.locked).ledgerAnimation(value: gate.error)
    }
}

struct DeviceLockRow: View {
    private let gate = DeviceGate.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(get: { gate.enabled }, set: gate.authenticate)) {
                Label("Face ID 与设备密码", systemImage: "faceid")
            }.disabled(gate.checking).frame(minHeight: 48)
            Text(gate.error ?? "回到前台时验证身份，后台同步照常进行。")
                .font(.caption).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
        }.ledgerAnimation(value: gate.error)
    }
}
