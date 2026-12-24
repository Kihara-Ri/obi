// 组装 iPhone 的账本入口、钥匙串和 Bundle 中登记的授权回调。
import ObiNetwork
import ObiSync
import SwiftUI

@main
struct ObiApp: App {
    @UIApplicationDelegateAdaptor(ObiDelegate.self) private var appDelegate
    private let session: AccountSession?
    private let sampleDirectory: URL?

    init() {
        let directory = URL.applicationSupportDirectory.appending(path: "Obi", directoryHint: .isDirectory)
        #if DEBUG
        let sample = FileManager.default.fileExists(atPath: directory.appending(path: "local-sample").path)
        sampleDirectory = sample ? directory : nil
        let account = sample ? URL.applicationSupportDirectory.appending(path: "ObiOnline") : directory
        #else
        sampleDirectory = nil
        let account = directory
        #endif
        let bundle = Bundle.main
        guard let scheme = bundle.bundleIdentifier,
              let urlTypes = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]],
              urlTypes.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains(scheme) == true })
        else {
            session = nil
            return
        }

        session = AccountSession(
            directory: account,
            tokens: KeychainTokenStore(service: scheme + ".OAuth"),
            callbackScheme: scheme,
            clientName: "Obi"
        )
        if let session { BackgroundUploads.register(session) }
    }

    var body: some Scene {
        WindowGroup {
            if let session {
                AccountRoot(session: session, sampleDirectory: sampleDirectory)
                    .obiType(.body)
                    .onOpenURL { url in
                        if let action = QuickAction.parse(url) { QuickRequests.shared.pending = action }
                    }
            } else {
                ContentUnavailableView("应用授权配置缺失", systemImage: "exclamationmark.triangle")
            }
        }
    }
}
