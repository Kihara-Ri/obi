// 组装 iPhone 的账本入口、钥匙串和 Bundle 中登记的授权回调。
import ObiNetwork
import ObiSync
import SwiftUI

@main
struct ObiApp: App {
    private let session: AccountSession?

    init() {
        let bundle = Bundle.main
        guard let scheme = bundle.bundleIdentifier,
              let urlTypes = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]],
              urlTypes.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains(scheme) == true })
        else {
            session = nil
            return
        }

        session = AccountSession(
            directory: URL.applicationSupportDirectory.appending(path: "Obi", directoryHint: .isDirectory),
            tokens: KeychainTokenStore(service: scheme + ".OAuth"),
            callbackScheme: scheme,
            clientName: "Obi"
        )
    }

    var body: some Scene {
        WindowGroup {
            if let session {
                AccountRoot(session: session)
            } else {
                ContentUnavailableView("应用授权配置缺失", systemImage: "exclamationmark.triangle")
            }
        }
    }
}
