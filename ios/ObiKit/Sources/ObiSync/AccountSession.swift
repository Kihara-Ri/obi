// 串联服务器发现、授权和账户恢复，并为同一数据目录协调登录与退出。
import Foundation
import ObiCore
import ObiLocal
import ObiNetwork
import Synchronization

/// App 启动与登录入口。数据目录由 App 传入（Application Support 下的子目录），里面存账户信息、副本文件、队列文件。
@MainActor
public struct AccountSession {
    /// App 的数据目录。
    public let directory: URL
    /// 令牌存储；真机用钥匙串，测试用内存。
    public let tokens: any TokenStore
    /// 私有回调 scheme（App 的 Bundle ID，例如 `io.github.example.obi`），由 App 从 Info.plist 读出传入。
    public let callbackScheme: String
    /// 动态注册时报给服务器的名字，会显示在服务器设置页「MCP 服务」的连接列表里。
    public let clientName: String

    let disk: LedgerDisk
    let session: URLSession
    let state = State()

    final class State {
        var model: LedgerModel?
        var busy = false
        var restoring: Task<LedgerModel?, Never>?
    }

    /// 创建入口。
    public init(directory: URL, tokens: any TokenStore, callbackScheme: String, clientName: String) {
        self.init(directory: directory, tokens: tokens, callbackScheme: callbackScheme,
                  clientName: clientName, session: .shared)
    }

    init(directory: URL, tokens: any TokenStore, callbackScheme: String, clientName: String, session: URLSession) {
        self.directory = directory
        self.tokens = tokens
        self.callbackScheme = callbackScheme
        self.clientName = clientName
        self.session = session
        disk = LedgerDisk(directory: directory)
    }

    /// 启动时调用：有已保存的账户就打开它的账本（先读本地副本，不等网络）；没有返回 nil，界面进登录页。
    public func restore() -> LedgerModel? {
        if let model = state.model { return model }
        guard !state.busy else { return nil }

        // 定稿的同步签名要求返回前还原副本。在独立 actor 读盘，只在这里桥接等待结果。
        let result = Mutex<StoredLedger?>(nil)
        let ready = DispatchSemaphore(value: 0)
        let disk = self.disk
        Task.detached {
            let local = try? await disk.open()
            result.withLock { $0 = local }
            ready.signal()
        }
        ready.wait()
        return result.withLock { $0 }.map(open)
    }

    /// 用户输入服务器地址后登录：发现、注册（同一服务器复用已注册的 client_id）、完成设备授权、
    /// 换令牌、保存账户，返回已打开并开始首次整份同步的账本。错误为 `SignInError` 或 `APIError`。
    public func signIn(address: String, web: any WebAuthenticating) async throws -> LedgerModel {
        guard !state.busy else { throw SignInError.failed("正在处理账户操作") }
        state.busy = true
        defer { state.busy = false }
        do {
            let origin = try ServerDiscovery.normalize(address)
            let existing: LedgerModel?
            if let model = state.model {
                existing = model
            } else {
                existing = try await disk.open().map(open)
            }
            let wasLocal = existing?.isLocal == true
            if let account = existing?.account, !wasLocal, account.origin != origin {
                throw SignInError.failed("请先退出当前服务器账户")
            }
            if wasLocal { try await checkLocalLedger(against: origin) }
            if let existing, existing.connection == nil || existing.isSigningOut {
                throw SignInError.failed("请先完成当前账户的退出")
            }

            let server = try await ServerDiscovery(session: session).discover(address)
            if wasLocal, server.apiLevel < 2 { throw SignInError.failed("服务器版本过旧，不能并入这台手机的账本，请先升级服务器") }
            let clientID = try await registeredClient(for: server, account: wasLocal ? nil : existing?.account)
            let credentials = try await authorize(at: server, clientID: clientID, web: web)
            let account = AccountInfo(origin: server.origin, clientID: clientID, signedInAt: Date())
            let connection = connect(server)
            if let existing { await existing.suspendRefresh() }
            if wasLocal { try await existing?.markOfflineQueue() }
            do {
                try await disk.saveAccount(account, server: server, tokens: credentials, store: tokens)
            } catch {
                if let existing, let previous = existing.connection {
                    await previous.api.resumeAuthorization()
                    existing.resume(with: previous)
                }
                throw error
            }
            if let existing {
                existing.account = account
                if wasLocal { existing.needsMerge = true }
                existing.resume(with: connection, full: true)
                return existing
            }
            let local = StoredLedger(account: account, server: server, snapshot: LedgerSnapshot(),
                                     lastSynced: nil, pending: [], outboxFailure: nil, requiresFullPull: false)
            let model = open(local)
            model.scheduleRefresh()
            return model
        } catch {
            throw signInError(error)
        }
    }

    /// 授权失效后在同一服务器上重新登录，保留本地副本与队列。
    public func reauthorize(_ model: LedgerModel, web: any WebAuthenticating) async throws {
        guard !state.busy, state.model === model, !model.isSigningOut,
              let account = model.account, let connection = model.connection, let server = connection.server
        else { throw SignInError.failed("无法重新授权当前账户") }
        state.busy = true
        defer { state.busy = false }
        do {
            let credentials = try await authorize(at: server, clientID: account.clientID, web: web)
            let renewed = AccountInfo(origin: account.origin, clientID: account.clientID, signedInAt: Date())
            await model.suspendRefresh()
            do {
                try await disk.saveAccount(renewed, server: server, tokens: credentials, store: tokens)
            } catch {
                await connection.api.resumeAuthorization()
                model.resume(with: connection)
                throw error
            }
            model.account = renewed
            model.resume(with: connect(server))
        } catch {
            throw signInError(error)
        }
    }

    /// 退出：尽力撤销令牌、删除钥匙串条目、账户信息与本地副本。队列里还有未发送的操作时由界面先确认。
    public func signOut(_ model: LedgerModel) async {
        guard !state.busy, state.model === model, let account = model.account else { return }
        state.busy = true
        defer { state.busy = false }
        await model.suspendRefresh(closing: true)
        if let connection = model.connection,
           let credentials = try? await disk.credentials(for: account.origin, store: tokens) {
            await connection.revoke(credentials, session: session)
        }
        do {
            try await disk.clearAccount(account, store: tokens)
            model.finishSignOut()
            state.model = nil
        } catch {
            model.phase = .failed(message: "无法清理本地账户：\(error.localizedDescription)")
        }
    }

    func open(_ local: StoredLedger) -> LedgerModel {
        let model = LedgerModel(local, disk: disk, connection: local.server.map(connect) ?? LedgerConnection(local: disk.localDirectory))
        state.model = model
        return model
    }

    private func connect(_ server: DiscoveredServer) -> LedgerConnection {
        LedgerConnection(server: server, tokens: tokens, session: session)
    }

    private func registeredClient(for server: DiscoveredServer, account: AccountInfo?) async throws -> String {
        if let account { return account.clientID }
        if let saved = await disk.registration(for: server.origin, scheme: callbackScheme) { return saved }
        let clientID = try await ClientRegistration(session: session).register(
            at: server, callbackScheme: callbackScheme, clientName: clientName
        )
        try await disk.saveRegistration(.init(origin: server.origin, callbackScheme: callbackScheme, clientID: clientID))
        return clientID
    }

    private func authorize(at server: DiscoveredServer, clientID: String, web: any WebAuthenticating) async throws -> OAuthTokens {
        let authorization = try AuthorizationSession(server: server, clientID: clientID, callbackScheme: callbackScheme)
        let callback = try await web.authenticate(url: authorization.authorizationURL, callbackScheme: callbackScheme)
        return try await authorization.exchange(callback: callback, session: session)
    }

    private func signInError(_ error: any Error) -> any Error {
        switch error {
        case is CancellationError: SignInError.cancelled
        case OAuthError.accessDenied: SignInError.denied
        case is APIError, is SignInError: error
        default: SignInError.failed(error.localizedDescription)
        }
    }
}
