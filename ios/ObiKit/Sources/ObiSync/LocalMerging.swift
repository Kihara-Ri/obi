// 连接服务器后先把离线账本按顺序并进去，再恢复日常同步（D-074）。中断后下次从剩下的继续。
import Foundation
import ObiCore
import ObiLocal
import ObiNetwork

extension LedgerModel {
    func mergeLocal(disk: LedgerDisk, api: APIClient) async throws {
        guard disk.hasLocalLedger else { needsMerge = false; return }
        do {
            let ledger = try LocalLedger(directory: disk.localDirectory)
            mergeRemaining = try await ledger.remaining()
            var server = LedgerSnapshot()
            try await pull(api, into: &server)
            try await ledger.beginMerge(server: server)
            while !suspended, let step = try await ledger.nextMerge(settings: server.settings, modules: server.modules ?? .null) {
                switch step {
                case .skip(let operation): try await ledger.finishMerge(operation, reply: nil)
                case .conflict(let operation, let message):
                    try await hold(operation, state: .needsAttention(status: 409, message: message))
                    try await ledger.finishMerge(operation, reply: nil)
                case .send(let operation):
                    let reply: APIResponse
                    do {
                        reply = try await api.post(operation.path, body: operation.body, idempotencyKey: operation.key,
                                                   occurredAt: operation.at)
                    } catch let error as APIError {
                        guard let rejection = IdempotentWrites.rejection(error) else { throw error }
                        try await hold(operation, state: rejection)
                        try await ledger.finishMerge(operation, reply: nil)
                        // 被拒绝多半是服务器刚有改动，重新核对后再继续。
                        try await pull(api, into: &server)
                        try await ledger.beginMerge(server: server)
                        break
                    }
                    if (try? JSONValue(data: reply.body)).map({ $0["replayed"] == nil }) == true {
                        try await ledger.finishMerge(operation, reply: reply.body)
                        try await pull(api, into: &server)
                    } else {
                        // 服务器记过这次操作但没留下回应，改用当前账本里的结果。
                        try await pull(api, into: &server)
                        let current = LocalLedger.settingKey(operation.path).flatMap { server.settings[$0] }
                        try await ledger.finishMerge(operation, reply: current?.encoded())
                    }
                    try await ledger.advanceMerge(server: server)
                }
                mergeRemaining = try await ledger.remaining()
            }
            guard !suspended else { return }
            let aliases = try await ledger.aliases()
            try await updateQueue { items in
                for index in items.indices where !aliases.isEmpty {
                    let body = try LocalRebase.rewrite(items[index].body, path: "", settings: .object([]), aliases: aliases)
                    items[index] = items[index].with(body: body)
                }
            }
        }
        // 先要求整份拉取再删离线账本，之后任何一步中断都能补齐。
        requiresFullPull = true
        try await disk.requireFullPull()
        try await disk.discardLocalLedger()
        needsMerge = false
        mergeRemaining = 0
    }

    /// 合并没做完就断开：被服务器拒绝的几项回到离线账本里，下次再并。
    func returnToLocal(disk: LedgerDisk) async throws {
        let ledger = try LocalLedger(directory: disk.localDirectory)
        let reopened = Set(try await ledger.reopen(pending.map { $0.id.uuidString.lowercased() }))
        try await updateQueue { $0.removeAll { reopened.contains($0.id.uuidString.lowercased()) } }
    }

    /// 离线时没来得及写进本机账本的操作，连接后也要换版本号。
    func markOfflineQueue() async throws {
        try await updateQueue { items in
            for index in items.indices where LocalLedger.revisionPaths.contains(items[index].path) { items[index].rebase = .needed }
        }
    }

    func rebase(_ operation: PendingOperation, api: APIClient) async throws {
        var server = LedgerSnapshot()
        try await pull(api, into: &server)
        let body = try LocalRebase.rewrite(operation.body, path: operation.path, settings: server.settings, aliases: [:])
        try await updateQueue { items in
            guard let index = items.firstIndex(where: { $0.id == operation.id }) else { return }
            items[index] = items[index].with(body: body)
            items[index].rebase = .done
        }
    }

    private func hold(_ operation: LocalOperation, state: PendingState) async throws {
        guard let id = UUID(uuidString: operation.key) else { return }
        var item = PendingOperation(id: id, path: operation.path, body: operation.body, summary: operation.summary,
                                    createdAt: Date(timeIntervalSince1970: TimeInterval(operation.at)), state: state)
        if LocalLedger.revisionPaths.contains(operation.path) { item.rebase = .done }
        try await updateQueue { [item] items in if !items.contains(where: { $0.id == id }) { items.append(item) } }
    }

    /// 按游标只取变化的部分，每并入一项都要取一次。拼不上时改取整份。
    private func pull(_ api: APIClient, into server: inout LedgerSnapshot) async throws {
        let sync = SyncAPI(client: api)
        if server.cursor != nil, case .changes(let data, _) = try await sync.changes(since: server.cursor, etag: nil),
           let changes = try? SyncChanges(data: data), (try? server.apply(changes)) != nil { return }
        guard case .changes(let data, _) = try await sync.changes(since: nil, etag: nil) else { throw APIError.invalidResponse }
        try server.apply(SyncChanges(data: data))
    }
}

extension PendingOperation {
    /// 换正文，标识、时间与状态不变。
    func with(body: Data) -> PendingOperation {
        var copy = PendingOperation(id: id, path: path, body: body, summary: summary, createdAt: createdAt,
                                    state: state, reservationLink: reservationLink)
        copy.undoUntil = undoUntil
        copy.rebase = rebase
        return copy
    }
}
