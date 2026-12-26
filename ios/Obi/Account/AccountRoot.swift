// 恢复账本并协调登录、重授权、退出与进入前台后的刷新。
import Network
import ObiNetwork
import ObiSync
import SwiftUI

struct AccountRoot: View {
    let session: AccountSession
    let sampleDirectory: URL?
    @State private var uploads = BackgroundUploads()
    @State private var progress = UploadProgress()
    @State private var sample: LedgerModel?
    @State private var showingLogin = false

    @Environment(\.scenePhase) private var scenePhase
    @State private var model: LedgerModel?
    @State private var covers: CoverLoader?
    @State private var didRestore = false
    @State private var signing = false
    @State private var message: String?
    @State private var splash = true
    @State private var entered = false

    var body: some View {
        ZStack {
            if let model {
                LedgerTabs(model: model, covers: covers, reauthorize: reauthorize, signOut: signOut, entered: entered)
                    .modifier(ShortcutPresenter(ledger: model, covers: covers, reauthorize: reauthorize,
                                                available: !showingLogin && !signing))
                    .environment(\.coverLoader, covers)
                    .task(id: model.snapshot.cursor) { await covers?.warm() }
                    .id(ObjectIdentifier(model))
                    .disabled(signing || showingLogin)
                    .accessibilityHidden(showingLogin)
                    .transition(.opacity)
                if showingLogin {
                    SignInView(flow: loginFlow(), cancel: { showingLogin = false }).transition(.opacity)
                }
            } else if didRestore {
                SignInView(flow: loginFlow(), local: startLocal)
                    .modifier(SplashEntrance(entered: entered))
                    .transition(.opacity)
            } else {
                Color.clear
            }
        }
        // 账本的内容入场已由 StageEntrance 独立完成；不能缩放整个导航栈，
        // 否则底栏也会随开屏移动，且导航栈的安全区在转场中重新协商。
        .background(ObiInk.page.ignoresSafeArea())
        .overlay {
            if splash { SplashView(ready: didRestore, open: { entered = true }, done: { splash = false }) }
        }
        .ledgerAnimation(value: model.map(ObjectIdentifier.init))
        .ledgerAnimation(value: didRestore)
        .task {
            guard !didRestore else { return }
            // 先让唱片画出来，再读账本。
            try? await Task.sleep(for: .milliseconds(80))
            #if DEBUG
            if let sampleDirectory {
                do { sample = try await LedgerModel.openLocalSample(directory: sampleDirectory) }
                catch { present(error) }
            }
            #endif
            setModel(await session.restoreAsync() ?? sample)
            didRestore = true
            if scenePhase == .active { await refresh() }
        }
        .task { await refreshOnReconnect() }
        .onChange(of: scenePhase) { _, phase in
            model?.setRatePreparationActive(phase != .background)
            if phase == .active { Task { await refresh() } }
            if phase == .background, let model { uploads.continueUpload(model) }
        }
        .onChange(of: model?.sendingID) {
            if scenePhase == .active, let model { progress.follow(model) }
        }
        .onChange(of: model?.hasUploads) {
            guard let model else { return }
            BackgroundUploads.reconcile(model)
            if scenePhase == .background && model.hasUploads { uploads.continueUpload(model) }
        }
        .ledgerAnimation(value: showingLogin)
        .alert("账户操作失败", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("好") { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private func setModel(_ model: LedgerModel?) {
        if self.model !== model { self.model?.setRatePreparationActive(false) }
        model?.setRatePreparationActive(scenePhase != .background)
        covers = model.flatMap { $0.isLocalSample ? nil : CoverLoader(ledger: $0) }
        self.model = model
    }

    private func refresh() async {
        guard !signing else { return }
        await model?.refresh()
    }

    private func refreshOnReconnect() async {
        let monitor = NWPathMonitor()
        let (paths, updates) = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
        monitor.pathUpdateHandler = { updates.yield($0.status == .satisfied) }
        monitor.start(queue: DispatchQueue(label: "obi.account.reachability"))
        defer { monitor.cancel(); updates.finish() }
        var disconnected = false
        for await available in paths {
            if available && disconnected && scenePhase == .active { await refresh() }
            disconnected = !available
        }
    }

    private func loginFlow() -> SignInFlow {
        let saved = UserDefaults.standard.string(forKey: SignInFlow.savedServer).flatMap(URL.init(string:))
        return SignInFlow(server: saved, authorize: signIn)
    }

    private func signIn(_ origin: URL, code: String) async throws {
        guard !signing else { throw CancellationError() }
        signing = true
        defer { signing = false }
        // 长期授权。退出登录或在服务器上撤销后失效。
        let auth = NativeAuthorization(origin: origin, code: code, remember: true)
        if let model, model.account != nil, !model.isLocalSample, !model.isLocal {
            try await session.reauthorize(model, web: auth)
            Task { await model.refresh() }
        } else {
            let online = try await session.signIn(address: origin.absoluteString, web: auth)
            showingLogin = false
            setModel(online)
            Task { await online.refresh() }
        }
        UserDefaults.standard.set(origin.absoluteString, forKey: SignInFlow.savedServer)
    }

    private func reauthorize() async {
        guard !signing, let model else { return }
        guard !model.isLocalSample, !model.isLocal, let origin = model.account?.origin else { return showingLogin = true }
        ReauthorizeSheet.present(SignInFlow(server: origin, locked: true, authorize: signIn))
    }

    private var signOut: LedgerSignOut {
        LedgerSignOut(clear: clear, prepare: prepareCopy,
                      cancel: { if let model { await session.cancelCopy(of: model) } }, keep: keepLocal)
    }

    private func startLocal() async throws {
        setModel(try await session.startLocal())
    }

    private func prepareCopy(_ progress: @escaping @MainActor @Sendable (Int, Int) -> Void) async throws -> OfflineCopyReport {
        guard let model else { throw CancellationError() }
        let disk = covers?.disk
        return try await session.prepareCopy(of: model, cached: { path, query in
            query.isEmpty ? await disk?.saved(path) : nil
        }, progress: progress)
    }

    private func keepLocal() async throws {
        guard !signing, let model, let origin = model.account?.origin else { return }
        signing = true
        defer { signing = false }
        let old = covers
        try await session.keepLocal(model)
        UserDefaults.standard.set(origin.absoluteString, forKey: SignInFlow.savedServer)
        setModel(model)
        await old?.clear()
        await model.refresh()
    }

    private func clear() async {
        guard !signing, let model else { return }
        signing = true
        defer { signing = false }
        if !model.isLocalSample, !model.isLocal, let origin = model.account?.origin {
            UserDefaults.standard.set(origin.absoluteString, forKey: SignInFlow.savedServer)
        }
        await session.signOut(model)
        await covers?.clear()
        setModel(await session.restoreAsync() ?? sample)
    }

    private func present(_ error: any Error) {
        guard !(error is CancellationError), (error as? SignInError) != .cancelled else { return }
        message = (error as? SignInError)?.errorDescription
            ?? (error as? APIError)?.errorDescription
            ?? error.localizedDescription
    }
}
