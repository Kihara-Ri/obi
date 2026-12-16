// 长按图标、桌面小组件和快捷指令共享四个固定入口，不接受任意路径或操作正文。
import SwiftUI

enum QuickAction: String, CaseIterable, Identifiable, Sendable {
    case scan, add, lookup, inbox
    var id: String { rawValue }

    static func parse(_ url: URL, scheme: String? = Bundle.main.bundleIdentifier) -> Self? {
        guard let scheme, let action = allCases.first(where: {
            url.absoluteString == scheme + "://quick/" + $0.rawValue
        }) else { return nil }
        return action
    }
}

@MainActor @Observable final class QuickRequests {
    static let shared = QuickRequests()
    var pending: QuickAction?
}

final class ObiDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = ObiScene.self
        return configuration
    }
}

final class ObiScene: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let scene = scene as? UIWindowScene { DeviceGate.shared.attach(scene) }
        if let item = options.shortcutItem { QuickRequests.shared.pending = QuickAction(rawValue: item.type) }
    }

    func sceneWillResignActive(_ scene: UIScene) { DeviceGate.shared.deactivate(background: false) }
    func sceneDidEnterBackground(_ scene: UIScene) { DeviceGate.shared.deactivate(background: true) }
    func sceneDidBecomeActive(_ scene: UIScene) { DeviceGate.shared.activate() }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        let target = QuickAction(rawValue: shortcutItem.type)
        if let target { QuickRequests.shared.pending = target }
        completionHandler(target != nil)
    }
}
