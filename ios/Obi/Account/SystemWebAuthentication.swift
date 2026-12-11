// 保留系统认证会话直到回调，使用发起操作的前台窗口呈现。
import AuthenticationServices
import ObiNetwork
import ObiSync
import UIKit

@MainActor
final class SystemWebAuthentication: WebAuthenticating {
    private final class Presentation: NSObject, ASWebAuthenticationPresentationContextProviding {
        let window: UIWindow

        init(window: UIWindow) { self.window = window }

        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window }
    }

    private struct Attempt {
        let id: UUID
        let presentation: Presentation
        let session: ASWebAuthenticationSession
        let continuation: CheckedContinuation<URL, any Error>
    }

    private var attempt: Attempt?

    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        try Task.checkCancellation()
        guard attempt == nil else { throw SignInError.failed("已有登录正在进行") }
        guard let anchor = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive && $0.keyWindow != nil })?.keyWindow
        else { throw SignInError.failed("无法打开系统登录窗口") }

        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let session = ASWebAuthenticationSession(url: url, callback: .customScheme(callbackScheme)) {
                    [weak self] callback, error in
                    let result = Self.result(callback, error: error)
                    Task { @MainActor in self?.finish(id, result: result) }
                }
                session.prefersEphemeralWebBrowserSession = false
                let presentation = Presentation(window: anchor)
                session.presentationContextProvider = presentation
                attempt = Attempt(id: id, presentation: presentation, session: session, continuation: continuation)
                guard !Task.isCancelled else {
                    cancel(id)
                    return
                }
                if !session.start() {
                    finish(id, result: .failure(SignInError.failed("无法打开系统登录窗口")))
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }

    private nonisolated static func result(_ url: URL?, error: (any Error)?) -> Result<URL, any Error> {
        if let error {
            if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                return .failure(CancellationError())
            }
            return .failure(error)
        }
        if let url { return .success(url) }
        return .failure(SignInError.failed("系统登录未返回授权结果"))
    }

    private func finish(_ id: UUID, result: Result<URL, any Error>) {
        guard let current = attempt, current.id == id else { return }
        attempt = nil
        current.continuation.resume(with: result)
    }

    private func cancel(_ id: UUID) {
        guard let current = attempt, current.id == id else { return }
        finish(id, result: .failure(CancellationError()))
        current.session.cancel()
    }
}
