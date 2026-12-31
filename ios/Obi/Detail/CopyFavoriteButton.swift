// 喜欢随账本写队列发送，读取按登录连接缓存，对照 web/src/components/LikeHeart/useAlbumFavorite.ts。
import ObiCore
import ObiEntry
import ObiNetwork
import ObiSync
import SwiftUI

struct CopyFavoriteButton: View {
    let recordID: String
    let model: LedgerModel

    @State private var cached: CopyFavoriteState?
    @State private var cachedKey: String?
    @State private var loading = true
    @State private var saving = false
    @State private var error: String?

    private struct Read: Equatable {
        let key: String?
        let client: ObjectIdentifier?
        let synced: Date?
        let pending: [PendingOperation]
    }

    private var key: String? {
        model.account.map { "obi.favorite." + $0.origin.absoluteString + "/" + $0.clientID }
    }

    var body: some View {
        let cache = cachedKey == key ? cached : nil
        let pending = model.pending.filter { operation in
            guard let intent = CopyFavoriteState.intent(path: operation.path, fields: operation.fields) else { return false }
            return cache?.includes(intent.recordID, copy: recordID) ?? (intent.recordID == recordID)
        }
        let waiting = pending.last { $0.state == .waiting }
        let liked = waiting.flatMap { CopyFavoriteState.intent(path: $0.path, fields: $0.fields)?.liked }
            ?? cache.map { $0.favorites[recordID] == true }
        let read = Read(key: key, client: model.apiClient.map(ObjectIdentifier.init),
                        synced: model.lastSynced, pending: pending)
        HStack {
            Button {
                if let liked { Task { await toggle(!liked) } }
            } label: {
                Image(systemName: liked == true ? "heart.fill" : "heart")
                    .foregroundStyle(liked == true ? ObiInk.red : ObiInk.muted)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(liked == true ? "取消喜欢" : "喜欢")
            .disabled(liked == nil || saving || waiting != nil || (loading && model.phase != .offline))
            .accessibilityValue(liked == nil ? "喜欢状态未知" : liked == true ? "已喜欢" : "未喜欢")
            FlowQueueStatus(ledger: model, operations: pending)
        }
        .ledgerAnimation(value: liked)
        .task(id: read) { await load(key: read.key, waiting: waiting != nil) }
        .sensoryFeedback(.error, trigger: error) { _, next in next != nil }
        .alert("操作失败", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func load(key requestedKey: String?, waiting: Bool) async {
        guard requestedKey == key else { return }
        if cachedKey != requestedKey {
            cachedKey = requestedKey
            cached = requestedKey.flatMap { UserDefaults.standard.data(forKey: $0) }
                .flatMap { try? JSONDecoder().decode(CopyFavoriteState.self, from: $0) }
        }
        guard let requestedKey, let client = model.apiClient, !waiting else {
            loading = false
            return
        }
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        do {
            let response = try await client.get("/api/album-favorites")
            try Task.checkCancellation()
            guard key == requestedKey, client === model.apiClient,
                  let state = CopyFavoriteState(try JSONValue(data: response.body)) else { return }
            cached = state
            UserDefaults.standard.set(try JSONEncoder().encode(state), forKey: requestedKey)
        } catch {
            // 上次成功读取的状态可离线使用。
            guard !Task.isCancelled, cached == nil, model.phase != .offline else { return }
            if let urlError = error as? URLError,
               [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost]
                .contains(urlError.code) { return }
            self.error = error.localizedDescription
        }
    }

    private func toggle(_ liked: Bool) async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            let request = try RecordChanges.favorite(recordID: recordID, liked: liked)
            try await model.enqueue(path: request.path, body: request.body, summary: request.summary)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
