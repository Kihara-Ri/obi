// 将界面发起的写操作持久化，再交给账本同步按顺序发送。
import Foundation
import ObiNetwork

public extension LedgerModel {
    /// 写操作入队：先持久化，再触发一次 `refresh()`。`path` 不在可幂等写接口表里时抛错。
    func enqueue(path: String, body: Data, summary: String, operationID: UUID = UUID(),
                 reservationLink: PendingReservationLink? = nil) async throws {
        guard disk != nil else { return }
        guard IdempotentWrites.supported.contains(path) else { throw APIError.invalidAPIPath }
        guard reservationLink == nil || path == "/api/records" else { throw APIError.invalidAPIPath }
        guard !isSigningOut else { throw APIError.requiresLogin }
        let entry = PendingOperation(id: operationID, path: path, body: body, summary: summary,
                                     reservationLink: reservationLink)
        do {
            try await updateQueue { $0.append(entry) }
        } catch {
            phase = failurePhase(for: error)
            throw error
        }
        scheduleRefresh()
    }

    func claimRecordMatch(_ id: UUID) -> Bool { presentedRecordMatches.insert(id).inserted }

    func releaseRecordMatch(_ id: UUID) { presentedRecordMatches.remove(id) }

    var pendingRecordMatchIDs: [UUID] {
        pending.compactMap { op in
            if case .awaitingReservationMatch = op.state { return op.id }
            return nil
        }
    }

    /// 用户确认后，将已入库的提示和下一笔关联请求在同一次队列写盘中替换。
    func confirmRecordMatch(_ id: UUID, linkBody: Data, summary: String) async throws {
        guard !isSigningOut else { throw APIError.requiresLogin }
        let link = PendingReservationLink.selected(body: linkBody, summary: summary)
        try await updateQueue { items in
            guard let index = items.firstIndex(where: { $0.id == id }),
                  case .awaitingReservationMatch(let recordID) = items[index].state else { return }
            items[index] = link.operation(for: recordID, after: items[index])
        }
        releaseRecordMatch(id)
        scheduleRefresh()
    }

    /// 把一项 `.needsAttention` 改回 `.waiting` 并立即尝试发送（标识与正文不变）。
    func retry(_ id: PendingOperation.ID) async {
        guard disk != nil, !isSigningOut else { return }
        do {
            try await updateQueue { items in
                if let index = items.firstIndex(where: { $0.id == id }),
                   case .needsAttention = items[index].state {
                    items[index].state = .waiting
                }
            }
            scheduleRefresh()
            await refreshTask?.value
        } catch {
            phase = failurePhase(for: error)
        }
    }

    /// 从队列移除一项（用户确认放弃）。
    func discard(_ id: PendingOperation.ID) async {
        guard disk != nil, !isSigningOut else { return }
        do {
            try await updateQueue { $0.removeAll { $0.id == id } }
            releaseRecordMatch(id)
        } catch {
            phase = failurePhase(for: error)
        }
    }

    internal func updateQueue(_ edit: @Sendable (inout [PendingOperation]) -> Void) async throws {
        guard let disk else { return }
        let update = try await disk.editQueue(edit)
        // 两次磁盘操作的主线程续体可能逆序恢复。
        if update.revision > appliedQueueRevision {
            appliedQueueRevision = update.revision
            pending = update.items
        }
    }
}
