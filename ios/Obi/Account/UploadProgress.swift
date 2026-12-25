// 传照片时请系统在灵动岛显示进度，切到别的应用也继续传。样式和「停止」由系统提供。
import BackgroundTasks
import ObiSync
import UIKit

@MainActor final class UploadProgress {
    /// 改状态、备注这类小操作转眼就完成，不值得占用灵动岛。
    static let threshold = 512 * 1024
    private var following = false

    /// 只能在前台、由用户的操作引起时申请。同一时间只有一个。
    func follow(_ ledger: LedgerModel) {
        guard !following, ledger.sendingID != nil, !ledger.isLocal, ledger.apiClient != nil else { return }
        var tally = UploadTally()
        tally.update(ledger)
        guard tally.total >= Self.threshold else { return }
        let identifier = (Bundle.main.bundleIdentifier ?? "obi") + ".upload." + UUID().uuidString
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            MainActor.assumeIsolated {
                guard let task = task as? BGContinuedProcessingTask else { return task.setTaskCompleted(success: false) }
                self.run(task, ledger: ledger, tally: tally)
            }
        }
        guard registered else { return }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: UploadTally.title,
                                                       subtitle: tally.subtitle)
        // 系统繁忙时不排队，原有的后台续传照常工作。
        request.strategy = .fail
        following = (try? BGTaskScheduler.shared.submit(request)) != nil
    }

    private func run(_ task: BGContinuedProcessingTask, ledger: LedgerModel, tally: UploadTally) {
        var tally = tally
        let work = Task {
            while !Task.isCancelled, ledger.hasUploads, ledger.sendingID != nil || ledger.phase == .syncing {
                tally.update(ledger)
                task.progress.totalUnitCount = Int64(tally.total)
                task.progress.completedUnitCount = Int64(tally.sent)
                task.updateTitle(UploadTally.title, subtitle: tally.subtitle)
                try? await Task.sleep(for: .milliseconds(400))
            }
            following = false
            let finished = !ledger.hasUploads
            if finished { task.progress.completedUnitCount = task.progress.totalUnitCount }
            task.setTaskCompleted(success: finished)
        }
        // 用户点停止或系统收回时间：没传完的仍在队列里，回到前台后继续。
        task.expirationHandler = { work.cancel() }
    }
}

/// 按字节累计一轮上传的进度。中途新加入的操作计入总量。
struct UploadTally {
    static let title = "正在上传实物照片"
    private var sizes: [UUID: Int] = [:]
    private var left: Set<UUID> = []
    private(set) var sent = 0
    var total: Int { sizes.values.reduce(0, +) }
    var subtitle: String { "第 \(min(sizes.count, sizes.count - left.count + 1)) 项，共 \(sizes.count) 项" }

    @MainActor mutating func update(_ ledger: LedgerModel) {
        let waiting = ledger.pending.filter { $0.state == .waiting }.map { ($0.id, $0.body.count) }
        update(waiting, sending: ledger.sendingID, fraction: ledger.sentFraction)
    }

    mutating func update(_ waiting: [(UUID, Int)], sending: UUID?, fraction: Double) {
        for (id, size) in waiting { sizes[id] = size }
        left = Set(waiting.map(\.0))
        let done = sizes.filter { !left.contains($0.key) }.values.reduce(0, +)
        let current = sending.flatMap { left.contains($0) ? sizes[$0] : nil } ?? 0
        // 重试会从头发送，显示的进度不倒退。
        sent = max(sent, done + Int(Double(current) * fraction))
    }
}
