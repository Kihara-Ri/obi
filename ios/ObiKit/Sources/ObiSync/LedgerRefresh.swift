// 先发送待发写入，再按游标更新账本副本，按失败类别发布同步状态。
import Foundation
import ObiCore
import ObiNetwork

struct SyncFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct PullValidator {
    let since: String?
    let etag: String
}

extension LedgerModel {
    func runRefresh(disk: LedgerDisk, connection: LedgerConnection) async {
        do {
            try await sendPending(disk: disk, api: connection.api)
        } catch APIError.serverError(let response) {
            // 服务器可能已提交账本事务，随后在保存回执时返回 5xx。只读同步用于核对。
            if !suspended {
                do {
                    try await pullAndPrepareRates(disk: disk, api: connection.sync)
                } catch APIError.requiresLogin {
                    phase = failurePhase(for: APIError.requiresLogin)
                    return
                } catch {
                    // 保留原始写入失败，供用户判断待发操作。
                }
            }
            phase = failurePhase(for: APIError.serverError(response))
            return
        } catch {
            phase = failurePhase(for: error)
            return
        }

        guard !suspended else { return }
        do {
            try await pullAndPrepareRates(disk: disk, api: connection.sync)
            phase = .idle
        } catch {
            phase = failurePhase(for: error)
        }
    }

    func runRateRefresh(disk: LedgerDisk, connection: LedgerConnection) async {
        do {
            try await pullAndPrepareRates(disk: disk, api: connection.sync)
        } catch APIError.requiresLogin {
            // 共享客户端已经通知账本用常规路径处理授权失效。
        } catch {
            if !suspended { ratePreparation.pullFailed() }
        }
    }

    private func pullAndPrepareRates(disk: LedgerDisk, api: SyncAPI) async throws {
        try await pull(disk: disk, api: api)
        if !suspended { ratePreparation.didPull() }
    }

    private func sendPending(disk: LedgerDisk, api: APIClient) async throws {
        if needsMerge { try await mergeLocal(disk: disk, api: api) }
        while !suspended, let operation = await disk.firstWaiting() {
            guard !suspended else { return }
            if let deadline = operation.undoUntil {
                // 不持有磁盘锁，撤销或退出后及时结束等待。到期后原子领取，再重新读队首。
                if deadline > Date() {
                    try await Task.sleep(for: .milliseconds(200))
                } else {
                    try await updateQueue { items in
                        if let i = items.firstIndex(of: operation) { items[i].undoUntil = nil }
                    }
                }
                continue
            }
            guard pending.contains(where: { $0.id == operation.id && $0.state == .waiting }) else { continue }
            if operation.rebase == .needed {
                try await rebase(operation, api: api)
                continue
            }
            sendingID = operation.id
            defer { sendingID = nil }
            let response: APIResponse
            do {
                response = try await api.post(operation.path, body: operation.body,
                                              idempotencyKey: operation.id.uuidString.lowercased(),
                                              occurredAt: Int(operation.createdAt.timeIntervalSince1970),
                                              progress: { [weak self] sent in
                    Task { @MainActor in
                        guard let self, self.sendingID == operation.id else { return }
                        self.sentFraction = max(self.sentFraction, sent)
                    }
                })
            } catch let error as APIError {
                guard let rejection = IdempotentWrites.rejection(error) else { throw error }
                try await updateQueue { items in
                    if let index = items.firstIndex(where: { $0.id == operation.id }) {
                        items[index].state = rejection
                    }
                }
                continue
            }
            if IdempotentWrites.needsFullPull(response) {
                requiresFullPull = true
                try await disk.requireFullPull()
            }
            let recordID = acceptNewRecordReceipt(operation, body: response.body)
            let followUp = operation.reservationLink?.operation(for: recordID, after: operation)
            // 原操作与回执生成的关联命令在一次原子写盘中交接。重启只会重发其中一项。
            try await updateQueue { items in
                guard let index = items.firstIndex(where: { $0.id == operation.id }) else { return }
                if let followUp { items[index] = followUp } else { items.remove(at: index) }
            }
        }
    }

    private func pull(disk: LedgerDisk, api: SyncAPI) async throws {
        let since = requiresFullPull ? nil : snapshot.cursor
        let etag = validator.flatMap { $0.since == since && since != nil ? $0.etag : nil }
        let result = try await api.changes(since: since, etag: etag)
        switch result {
        case .notModified(let responseTag):
            guard let etag else { throw APIError.invalidResponse }
            validator = PullValidator(since: since, etag: responseTag ?? etag)
            pruneNewRecordHandoffs()
        case .changes(let data, let responseTag):
            let updated: LedgerSnapshot
            do {
                updated = try await disk.applying(data, to: snapshot, full: since == nil)
            } catch {
                requiresFullPull = true
                try await pullFullAfterInvalidChanges(disk: disk, api: api)
                return
            }
            try await publish(updated, since: since, etag: responseTag, disk: disk)
        }
    }

    private func pullFullAfterInvalidChanges(disk: LedgerDisk, api: SyncAPI) async throws {
        do {
            let full = try await api.changes(since: nil, etag: nil)
            guard case .changes(let data, let tag) = full else { throw APIError.invalidResponse }
            let replacement = try await disk.applying(data, to: snapshot, full: true)
            try await publish(replacement, since: nil, etag: tag, disk: disk)
        } catch APIError.requiresLogin {
            throw APIError.requiresLogin
        } catch {
            throw SyncFailure(message: "整份同步失败：\(error.localizedDescription)")
        }
    }

    private func publish(_ updated: LedgerSnapshot, since: String?, etag: String?, disk: LedgerDisk) async throws {
        try await disk.saveSnapshot(updated, full: since == nil)
        snapshot = updated
        pruneNewRecordHandoffs()
        lastSynced = Date()
        validator = etag.map { PullValidator(since: since, etag: $0) }
        requiresFullPull = false
    }

    private func pruneNewRecordHandoffs() {
        guard !newRecordHandoffs.isEmpty else { return }
        let current = tables
        newRecordHandoffs.removeAll { current.record(bytes: Array($0.recordID.utf8)) != nil }
    }

    func failurePhase(for error: any Error) -> SyncPhase {
        switch error {
        case APIError.networkUnavailable, APIError.timedOut: .offline
        case APIError.requiresLogin: .needsLogin
        case is LedgerSyncError, is SyncChangesError, is JSONValueError:
            .failed(message: "无法拼装服务器的账本副本")
        default: .failed(message: error.localizedDescription)
        }
    }
}
