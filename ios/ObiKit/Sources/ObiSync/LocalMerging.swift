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
            let server = try await serverState(api)
            try await ledger.beginMerge(server: server)
            var settings = server.settings, modules = server.modules
            while !suspended, let step = try await ledger.nextMerge(settings: settings, modules: modules) {
                switch step {
                case .skip(let operation): try await ledger.finishMerge(operation, reply: nil)
                case .conflict(let operation, let message):
                    try await hold(operation, state: .needsAttention(status: 409, message: message))
                    try await ledger.finishMerge(operation, reply: nil)
                case .send(let operation):
                    do {
                        let reply = try await api.post(operation.path, body: operation.body, idempotencyKey: operation.key,
                                                       occurredAt: operation.at)
                        // 回执里就是最新的整份设置，不必每次重新拉取账本。
                        if let json = try? JSONValue(data: reply.body), json["replayed"] == nil {
                            try await ledger.finishMerge(operation, reply: reply.body)
                            if let key = LocalLedger.settingKey(operation.path) { settings = settings.replacing(key, with: json) }
                            if operation.path == "/api/modules" { modules = json.replacing("configured", with: .bool(true)) }
                        } else {
                            // 服务器记过这次操作但没留下回应，改用当前账本里的结果。
                            (settings, modules) = try await latest(api)
                            let current = LocalLedger.settingKey(operation.path).flatMap { settings[$0] }
                            try await ledger.finishMerge(operation, reply: current?.encoded())
                        }
                    } catch let error as APIError {
                        guard let rejection = IdempotentWrites.rejection(error) else { throw error }
                        try await hold(operation, state: rejection)
                        try await ledger.finishMerge(operation, reply: nil)
                        if LocalLedger.settingKey(operation.path) != nil { (settings, modules) = try await latest(api) }
                    }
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
        let settings = try await serverState(api).settings
        let body = try LocalRebase.rewrite(operation.body, path: operation.path, settings: settings, aliases: [:])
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

    private func latest(_ api: APIClient) async throws -> (JSONValue, JSONValue) {
        let server = try await serverState(api)
        return (server.settings, server.modules)
    }

    private func serverState(_ api: APIClient) async throws -> SyncChanges {
        guard case .changes(let data, _) = try await SyncAPI(client: api).changes(since: nil, etag: nil) else { throw APIError.invalidResponse }
        return try SyncChanges(data: data)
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

private extension JSONValue {
    func replacing(_ key: String, with value: JSONValue) -> JSONValue {
        .object((objectMembers ?? []).filter { $0.key != key } + [JSONMember(key, value)])
    }
}
