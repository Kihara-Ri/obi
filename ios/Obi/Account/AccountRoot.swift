// 恢复账本并协调登录、重授权、退出与进入前台后的刷新。
import Network
import ObiNetwork
import ObiSync
import SwiftUI

struct AccountRoot: View {
    let session: AccountSession

    @Environment(\.scenePhase) private var scenePhase
    @State private var model: LedgerModel?
    @State private var covers: CoverLoader?
    @State private var didRestore = false
    @State private var signing = false
    @State private var message: String?
    @State private var browser = SystemWebAuthentication()

    var body: some View {
        ZStack {
            if let model {
                LedgerTabs(model: model, covers: covers, reauthorize: reauthorize, signOut: signOut)
                    .disabled(signing)
                    .transition(.opacity)
            } else if didRestore {
                SignInView(isSigning: signing, signIn: signIn)
                    .transition(.opacity)
            } else {
                ProgressView("正在打开账本")
                    .transition(.opacity)
            }
        }
        .ledgerAnimation(value: model != nil)
        .ledgerAnimation(value: didRestore)
        .task {
            guard !didRestore else { return }
            setModel(session.restore())
            didRestore = true
            if scenePhase == .active { await refresh() }
        }
        .task { await refreshOnReconnect() }
        .onChange(of: scenePhase) { _, phase in
            model?.setRatePreparationActive(phase != .background)
            if phase == .active { Task { await refresh() } }
        }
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
        covers = model.map { CoverLoader(ledger: $0) }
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

    private func signIn(_ address: String) async {
        guard !signing else { return }
        signing = true
        defer { signing = false }
        do {
            setModel(try await session.signIn(address: address, web: browser))
        } catch {
            present(error)
        }
    }

    private func reauthorize() async {
        guard !signing, let model else { return }
        signing = true
        defer { signing = false }
        do {
            try await session.reauthorize(model, web: browser)
            await model.refresh()
        } catch {
            present(error)
        }
    }

    private func signOut() async {
        guard !signing, let model else { return }
        signing = true
        defer { signing = false }
        await session.signOut(model)
        setModel(nil)
    }

    private func present(_ error: any Error) {
        guard !(error is CancellationError) else { return }
        message = (error as? SignInError)?.errorDescription
            ?? (error as? APIError)?.errorDescription
            ?? error.localizedDescription
    }
}
