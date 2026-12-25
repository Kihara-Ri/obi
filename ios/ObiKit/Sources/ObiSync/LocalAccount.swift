// 不连服务器使用账本：新建、退出时留在本机，以及数据目录里的离线账本位置（D-074）。
import Foundation
import ObiCore
import ObiLocal
import ObiNetwork

/// 退出时保留本机副本的结果。应用通过同步模块使用该类型。
public typealias OfflineCopyReport = ObiLocal.LocalCopyReport

extension LedgerDisk {
    static let localName = "local-ledger"
    static let copyName = "local-copy"

    nonisolated var localDirectory: URL { directory.appending(path: Self.localName, directoryHint: .isDirectory) }
    nonisolated var copyDirectory: URL { directory.appending(path: Self.copyName, directoryHint: .isDirectory) }
    nonisolated var hasLocalLedger: Bool { FileManager.default.fileExists(atPath: localDirectory.path) }

    /// 切到本机账本。先放好账本再改账户，中途退出时仍能从旧状态继续。
    func saveLocalAccount(_ account: AccountInfo) throws {
        try write(account, "account.json")
        try remove("server.json")
        queueClosed = false
    }

    func installCopy() throws {
        try remove(Self.localName)
        try FileManager.default.moveItem(at: copyDirectory, to: localDirectory)
    }

    func discardCopy() throws { try remove(Self.copyName) }
    func discardLocalLedger() throws { try remove(Self.localName) }
}

public extension AccountSession {
    /// 不连接服务器，在这台手机上新建账本。
    func startLocal() async throws -> LedgerModel {
        guard !state.busy, state.model == nil else { throw SignInError.failed("正在处理账户操作") }
        state.busy = true
        defer { state.busy = false }
        let account = AccountInfo.local()
        _ = try LocalLedger(directory: disk.localDirectory)
        try await disk.saveLocalAccount(account)
        let model = open(StoredLedger(account: account, server: nil, snapshot: LedgerSnapshot(), lastSynced: nil,
                                      pending: [], outboxFailure: nil, requiresFullPull: true))
        await model.refresh()
        return model
    }

    /// 退出服务器前把账本和图片备到本机。期间暂停同步，之后调用 `keepLocal` 或 `cancelCopy`。
    /// `cached` 先从手机已有的图片里找，服务器连不上时也能留下看过的图。
    func prepareCopy(of model: LedgerModel, cached: @escaping @Sendable (String, [URLQueryItem]) async -> Data?,
                     progress: @escaping @MainActor @Sendable (Int, Int) -> Void) async throws -> LocalCopyReport {
        guard !state.busy, state.model === model, let account = model.account, !account.isLocal, let api = model.connection?.api
        else { throw SignInError.failed("正在处理账户操作") }
        state.busy = true
        defer { state.busy = false }
        guard model.needsMerge || (model.lastSynced != nil && !model.requiresFullPull) else {
            throw SignInError.failed("账本还没有完整同步过，请连上服务器刷新一次再退出")
        }
        await model.pauseRefresh()
        // 上次的离线账本还没并完：直接沿用它，不另做副本。
        if model.needsMerge { return LocalCopyReport(missingImages: 0, hasFavorites: true) }
        do {
            try await disk.discardCopy()
            let favorites = try? await api.get("/api/album-favorites").body
            try Task.checkCancellation()
            return try await LocalLedger.copy(model.snapshot, favorites: favorites, origin: account.origin.absoluteString,
                                              to: disk.copyDirectory) { path, query in
                if let data = await cached(path, query) { return data }
                return try? await api.get(path, query: query).body
            } progress: { done, total in await progress(done, total) }
        } catch {
            try? await disk.discardCopy()
            if let connection = model.connection { model.resume(with: connection) }
            throw error
        }
    }

    /// 放弃留副本，继续使用服务器账户。
    func cancelCopy(of model: LedgerModel) async {
        try? await disk.discardCopy()
        if let connection = model.connection, !model.isSigningOut { model.resume(with: connection) }
    }

    /// 退出服务器并改用备好的本机账本。待处理的操作原样保留。
    func keepLocal(_ model: LedgerModel) async throws {
        guard !state.busy, state.model === model, let account = model.account, !account.isLocal, let connection = model.connection
        else { throw SignInError.failed("正在处理账户操作") }
        state.busy = true
        defer { state.busy = false }
        await model.suspendRefresh()
        do {
            if model.needsMerge { try await model.returnToLocal(disk: disk) } else { try await disk.installCopy() }
            try await disk.saveLocalAccount(.local())
        } catch {
            await connection.api.resumeAuthorization()
            model.resume(with: connection)
            throw error
        }
        if let credentials = try? await disk.credentials(for: account.origin, store: tokens) {
            await connection.revoke(credentials, session: session)
        }
        try? tokens.delete(for: account.origin)
        model.account = .local()
        model.needsMerge = false
        model.mergeRemaining = 0
        model.resume(with: LedgerConnection(local: disk.localDirectory), full: true)
    }

    internal func checkLocalLedger(against origin: URL) async throws {
        let ledger = try LocalLedger(directory: disk.localDirectory)
        if let source = try await ledger.source(), source != origin.absoluteString {
            throw SignInError.failed("这台手机的账本来自 \(source)，请先连回那台服务器")
        }
    }
}
