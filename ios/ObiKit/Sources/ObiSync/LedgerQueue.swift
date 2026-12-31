// 将界面发起的写操作持久化，再交给账本同步按顺序发送。
import Foundation
import ObiCore
import ObiLocal
import ObiNetwork

public extension LedgerModel {
    /// 写操作入队：先持久化，再触发一次 `refresh()`。`path` 不在可幂等写接口表里时抛错。
    func enqueue(path: String, body: Data, summary: String, operationID: UUID = UUID(),
                 reservationLink: PendingReservationLink? = nil, allowUndo: Bool = false) async throws {
        guard disk != nil else { return }
        guard IdempotentWrites.supported.contains(path) else { throw APIError.invalidAPIPath }
        guard reservationLink == nil || path == "/api/records" else { throw APIError.invalidAPIPath }
        guard !isSigningOut else { throw APIError.requiresLogin }
        var entry = PendingOperation(id: operationID, path: path, body: body, summary: summary,
                                     reservationLink: reservationLink)
        if needsMerge, LocalLedger.revisionPaths.contains(path) { entry.rebase = .needed }
        do {
            if allowUndo { entry.undoUntil = Date().addingTimeInterval(8) }
            try await updateQueue { [entry] in $0.append(entry) }
        } catch {
            phase = failurePhase(for: error)
            throw error
        }
        if !isSigningOut { lastWriteNotice = LedgerWriteNotice(id: entry.id, summary: entry.summary, path: entry.path, undoUntil: entry.undoUntil, body: entry.body) }
        scheduleRefresh()
    }

    /// 只替换服务器已拒绝的同一副本编辑。校验和替换在一次磁盘事务内完成。
    func redoRecordEdit(_ original: PendingOperation, body: Data, summary: String) async throws {
        guard disk != nil, !isSigningOut else { throw APIError.requiresLogin }
        guard let id = original.editRecordID, let payload = try? JSONValue(data: body),
              payload["id"]?.stringValue?.utf8.elementsEqual(id.utf8) == true, let revision = payload["revision"]?.intValue,
              body != original.body,
              let current = tables.record(bytes: Array(id.utf8)),
              current["revision"]?.intValue == revision, current["status"]?.stringValue != "trash",
              original.path != "/api/records" || snapshot.modules.map(Modules.init)?.acquisition != false else {
            throw SyncFailure(message: "副本已变化，请重新核对")
        }
        let replacement = PendingOperation(path: original.path, body: body, summary: summary)
        try await updateQueue { items in
            guard let index = items.firstIndex(of: original) else {
                throw SyncFailure(message: "该操作已处理，请返回待处理列表")
            }
            items.remove(at: index)
            items.append(replacement)
        }
        if !isSigningOut { lastWriteNotice = LedgerWriteNotice(id: replacement.id, summary: replacement.summary, path: replacement.path, body: replacement.body) }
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
        lastWriteNotice = LedgerWriteNotice(summary: summary, path: "/api/reservations")
        scheduleRefresh()
    }

    /// 把一项 `.needsAttention` 改回 `.waiting` 并立即尝试发送（标识与正文不变）。
    func retry(_ id: PendingOperation.ID) async {
        guard disk != nil, !isSigningOut, let original = pending.first(where: { $0.id == id }),
              case .needsAttention = original.state else { return }
        do {
            try await updateQueue { items in
                if let index = items.firstIndex(where: { $0.id == id }),
                   case .needsAttention = items[index].state {
                    items[index].state = .waiting
                    if items[index].rebase == .done { items[index].rebase = .needed }
                }
            }
            if !isSigningOut { lastWriteNotice = LedgerWriteNotice(id: id, summary: "重试　" + original.summary, path: "", body: original.body) }
            scheduleRefresh()
            await refreshTask?.value
        } catch {
            phase = failurePhase(for: error)
        }
    }

    /// 从队列移除一项（用户确认放弃）。
    func discard(_ id: PendingOperation.ID) async {
        guard disk != nil, !isSigningOut, let original = pending.first(where: { $0.id == id }) else { return }
        do {
            guard sendingID != id else { throw SyncFailure(message: "正在发送，请稍后核对结果") }
            try await updateQueue { $0.removeAll { $0.id == id } }
            releaseRecordMatch(id)
            if !isSigningOut { lastWriteNotice = LedgerWriteNotice(summary: "已放弃　" + original.summary, path: "", body: original.body) }
        } catch {
            phase = failurePhase(for: error)
        }
    }

    internal func updateQueue(_ edit: @Sendable (inout [PendingOperation]) throws -> Void) async throws {
        guard let disk else { return }
        let update = try await disk.editQueue(edit)
        // 两次磁盘操作的主线程续体可能逆序恢复。
        if update.revision > appliedQueueRevision {
            appliedQueueRevision = update.revision
            pending = update.items
        }
    }
}

public extension PendingOperation {
    var editRecordID: String? {
        guard case .needsAttention(let status, _) = state, status == 400 || status == 409,
              reservationLink == nil,
              ["/api/records/metadata", "/api/records/correction", "/api/records"].contains(path),
              let json = fields, json["revision"]?.intValue != nil,
              path != "/api/records" || json["price"] != nil else { return nil }
        return json["id"]?.stringValue
    }
}
