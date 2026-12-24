// 登录的两步状态：先确认服务器能连，再验证动态码。输满 6 位自动提交，失败时留在原处说明原因。
import Foundation
import ObiNetwork
import ObiSync

@MainActor @Observable
final class SignInFlow {
    enum Step: Equatable { case server, code }
    typealias Connect = @Sendable (String) async throws -> URL
    typealias Authorize = @MainActor (URL, String) async throws -> Void

    static let savedServer = "obi.lastServer"

    var address: String { didSet { if address != oldValue, step == .server { problem = nil } } }
    private(set) var step: Step
    private(set) var origin: URL?
    private(set) var code = ""
    /// 刚被拒绝的码，留在格子里直到用户重新输入。
    private(set) var rejected = ""
    private(set) var problem: String?
    private(set) var canRetry = false
    private(set) var busy = false
    private(set) var finished = false
    /// 授权过期时服务器固定，不能更换。
    let locked: Bool

    private let connect: Connect
    private let authorize: Authorize

    init(server: URL?, locked: Bool = false, connect: @escaping Connect = SignInFlow.discover, authorize: @escaping Authorize) {
        origin = server
        address = server.map(Self.label) ?? ""
        step = server == nil ? .server : .code
        self.locked = locked
        self.connect = connect
        self.authorize = authorize
    }

    var shown: String { rejected.isEmpty ? code : rejected }
    var canConnect: Bool { !busy && !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// 裸域名即可认出服务器，本机调试地址保留协议。
    static func label(_ url: URL) -> String {
        url.scheme == "https" ? String(url.absoluteString.dropFirst("https://".count)) : url.absoluteString
    }

    /// 全角数字与空格、连字符都来自正常的粘贴。
    static func digits(_ text: String) -> String {
        String(text.precomposedStringWithCompatibilityMapping.filter { $0.isASCII && $0.isNumber }.prefix(6))
    }

    func checkServer() async {
        guard canConnect, step == .server else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let url = try await connect(address)
            origin = url
            address = Self.label(url)
            clearCode()
            step = .code
        } catch {
            problem = Self.message(error)
        }
    }

    /// 不连服务器直接开始用。
    func start(_ local: () async throws -> Void) async {
        guard !busy, !finished else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do { try await local() } catch { problem = Self.message(error) }
    }

    func changeServer() {
        guard !busy, !locked else { return }
        clearCode()
        step = .server
    }

    /// 验证期间忽略按键，格子里始终是正在提交的那一组。
    func enter(_ text: String) async {
        let value = Self.digits(text)
        guard !busy, !finished, step == .code, value != code else { return }
        clearCode()
        code = value
        if value.count == 6 { await verify() }
    }

    func verify() async {
        guard !busy, code.count == 6, let origin else { return }
        busy = true
        problem = nil
        canRetry = false
        defer { busy = false }
        do {
            try await authorize(origin, code)
            finished = true
        } catch {
            guard let text = Self.message(error) else { return clearCode() }
            problem = text
            canRetry = Self.retryable(error)
            if !canRetry {
                rejected = code
                code = ""
            }
        }
    }

    private func clearCode() {
        code = ""
        rejected = ""
        problem = nil
        canRetry = false
    }

    /// 与网页一致：连接问题和服务端故障可用同一组码重试，其余要换新码。
    private static func retryable(_ error: any Error) -> Bool {
        switch error as? APIError {
        case .networkUnavailable, .timedOut, .transport, .serverError: true
        default: false
        }
    }

    private static func message(_ error: any Error) -> String? {
        if error is CancellationError || (error as? SignInError) == .cancelled { return nil }
        return (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    nonisolated static let discover: Connect = { address in
        let origin = try ServerDiscovery.normalize(address)
        #if os(iOS) && !targetEnvironment(simulator)
        if ["localhost", "localhost.", "::1", "[::1]", "127.0.0.1"].contains(origin.host?.lowercased() ?? "") {
            throw SignInError.failed("localhost 指向这台 iPhone，请填服务器的 HTTPS 地址")
        }
        #endif
        return try await ServerDiscovery().discover(address).origin
    }
}
