// 离开前台时延长正在进行的同步。系统唤醒与前台共享 AccountSession 和唯一的投递队列。
import BackgroundTasks
import ObiSync
import UIKit

@MainActor final class BackgroundUploads {
    static var identifier: String { (Bundle.main.bundleIdentifier ?? "obi") + ".outbox" }
    private var lease = UIBackgroundTaskIdentifier.invalid

    static func register(_ session: AccountSession) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            MainActor.assumeIsolated {
                let run = UploadRun(task)
                task.expirationHandler = { Task { @MainActor in run.finish(false) } }
                Task { @MainActor in
                    guard let ledger = await session.restoreAsync(), ledger.hasUploads else { run.finish(true); return }
                    schedule()
                    await ledger.refresh()
                    reconcile(ledger)
                    run.finish(!ledger.hasUploads)
                }
            }
        }
    }

    static func schedule() {
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60)
        // 后台刷新关闭时仍保留本地队列，回到前台或网络恢复后继续。
        try? BGTaskScheduler.shared.submit(request)
    }

    static func reconcile(_ ledger: LedgerModel) {
        // 本机账本不用联网，写入当场完成。
        guard ledger.apiClient != nil, !ledger.isLocal else { return }
        if ledger.hasUploads { schedule() }
        else { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier) }
    }

    func continueUpload(_ ledger: LedgerModel) {
        guard lease == .invalid, ledger.hasUploads || (ledger.apiClient != nil && ledger.phase == .syncing) else { return }
        if ledger.hasUploads, !ledger.isLocal { Self.schedule() }
        lease = UIApplication.shared.beginBackgroundTask(withName: "Obi 同步") { [weak self] in
            self?.endLease()
        }
        Task {
            defer { endLease() }
            await ledger.refresh()
            Self.reconcile(ledger)
        }
    }

    private func endLease() {
        guard lease != .invalid else { return }
        UIApplication.shared.endBackgroundTask(lease)
        lease = .invalid
    }
}

@MainActor private final class UploadRun {
    private var task: BGTask?
    init(_ task: BGTask) { self.task = task }
    func finish(_ success: Bool) {
        task?.expirationHandler = nil
        task?.setTaskCompleted(success: success)
        task = nil
    }
}
