// 将录入回执接到预定关联，对照 web/src/forms/record/{ReserveLink,DraftLink}.tsx。
import Foundation
import Observation
import ObiCore
import ObiEntry
import ObiReserve
import ObiSync

@MainActor enum ReserveEntryWorkflow {
    typealias Request = (path: String, body: Data, summary: String)

    static func request(_ entry: RecordEntryModel, context: ReserveEntryContext?, ledger: LedgerModel) throws -> Request {
        guard case .draft(let draft) = context else { return try entry.save() }
        guard LedgerModules(ledger.snapshot).acquisition, PurchaseDraft.read(ledger.snapshot).contains(where: { $0.id == draft.id }),
              ReserveQueue.draft(ledger, id: draft.id) == nil else { throw ReserveSubmissionError.draftChanged }
        return try entry.save(purchaseDraftID: draft.id)
    }

    static func enqueue(_ request: Request, context: ReserveEntryContext?, ledger: LedgerModel,
                        entry: RecordDraft, allowsWaiting: Bool) async throws -> ReserveMatch? {
        let wasOffline = ledger.phase == .offline || ledger.phase == .needsLogin
        let before = Set(ledger.pending.map(\.id) + ledger.newRecordHandoffs.map(\.preview.id))
        try await ledger.enqueue(path: request.path, body: request.body, summary: request.summary)
        guard LedgerModules(ledger.snapshot).trading else { return nil }

        let target: ReserveTarget?
        if case .wanted(let wanted) = context { target = wanted }
        else {
            if case .draft(let draft) = context, draft.wantedItemID != nil { return nil }
            guard ReserveRules.match(in: ReserveLedger(ledger.snapshot), title: entry.title, artist: entry.artist) != nil else { return nil }
            target = nil
        }
        let queued = ledger.pending.filter { !before.contains($0.id) && $0.path == request.path && $0.body == request.body }.map(\.id)
        let confirmed = ledger.newRecordHandoffs.filter {
            !before.contains($0.preview.id) && $0.preview.title == entry.title && $0.preview.artist == entry.artist
                && $0.preview.status == entry.status
        }.map(\.preview.id)
        let ids = Set(queued + confirmed)
        guard ids.count == 1, let id = ids.first, let key = storageKey(ledger) else { return nil }

        var intents = read(key)
        intents.append(.init(operationID: id, personID: target?.personID, itemID: target?.id, recordID: nil, deferred: false))
        save(intents, key)
        if target != nil {
            watch(ledger, key: key, id: id)
            return nil
        }
        if allowsWaiting, !wasOffline, ledger.phase != .offline, ledger.phase != .needsLogin {
            await ledger.refresh()
            if let match = resume(in: ledger, matchingOperation: id) { return match }
        }
        save(read(key).map { intent in
            var updated = intent
            if intent.operationID == id { updated.deferred = true }
            return updated
        }, key)
        return nil
    }

    static func queued(in ledger: LedgerModel) -> [PendingOperation] {
        guard let key = storageKey(ledger) else { return [] }
        let ids = Set(read(key).filter { $0.personID != nil }.map(\.operationID))
        return ledger.pending.filter { ids.contains($0.id) }
    }

    static func resume(in ledger: LedgerModel, matchingOperation: UUID? = nil) -> ReserveMatch? {
        guard LedgerModules(ledger.snapshot).trading, let key = storageKey(ledger) else { return nil }
        let intents = read(key)
        for intent in intents {
            let recordID = receivedID(intent, ledger)
            if intent.personID != nil {
                if matchingOperation == nil, recordID != nil { watch(ledger, key: key, id: intent.operationID) }
                continue
            }
            guard matchingOperation.map({ intent.operationID == $0 }) ?? intent.deferred else { continue }
            guard let recordID, let record = record(recordID, ledger) else { continue }
            drop(intent.operationID, key)
            let doc = ReserveLedger(ledger.snapshot)
            guard let hit = ReserveRules.match(in: doc, title: record.title ?? "", artist: record.artist ?? ""),
                  ReserveRules.canAssociate(record, to: hit, in: doc) else { continue }
            return ReserveMatch(target: hit, recordID: recordID)
        }
        return nil
    }

    static func finish(_ match: ReserveMatch, in ledger: LedgerModel,
                       saved: @escaping () -> Void, failed: @escaping (String) -> Void) {
        Task {
            do { try await confirm(match, in: ledger); saved() }
            catch { failed("已入库，但没能记为预定：\(error.localizedDescription)") }
        }
    }

    static func confirm(_ match: ReserveMatch, in ledger: LedgerModel) async throws {
        let doc = ReserveLedger(ledger.snapshot)
        guard let target = doc.targets.first(where: { $0.id == match.target.id && $0.personID == match.target.personID }),
              let record = record(match.recordID, ledger),
              ReserveRules.canAssociate(record, to: target, in: doc) else { throw ReserveSubmissionError.selectionChanged }
        try await ReserveQueue.enqueue(ledger, .found(target, recordID: match.recordID), revision: doc.revision)
    }

    private struct Intent: Codable {
        let operationID: UUID
        let personID: String?
        let itemID: String?
        var recordID: String?
        var deferred: Bool
    }

    private static func watch(_ ledger: LedgerModel, key: String, id: UUID) {
        guard storageKey(ledger) == key, LedgerModules(ledger.snapshot).trading,
              var intent = read(key).first(where: { $0.operationID == id }) else { return }
        let received = receivedID(intent, ledger)
        if let received, intent.recordID == nil {
            intent.recordID = received
            save(read(key).map { $0.operationID == id ? intent : $0 }, key)
        }
        if let received, let record = record(received, ledger), ReserveQueue.reserve(ledger) == nil {
            let doc = ReserveLedger(ledger.snapshot)
            guard let target = doc.targets.first(where: { $0.id == intent.itemID && $0.personID == intent.personID }),
                  ReserveRules.canAssociate(record, to: target, in: doc) else {
                drop(id, key)
                return
            }
            drop(id, key)
            Task {
                do { try await confirm(ReserveMatch(target: target, recordID: received), in: ledger) }
                catch {
                    // A local enqueue failure must remain recoverable when the user returns to 找专辑.
                    guard storageKey(ledger) == key else { return }
                    save(read(key) + [intent], key)
                }
            }
            return
        }
        withObservationTracking {
            _ = (ledger.pending, ledger.newRecordHandoffs, ledger.snapshot, ledger.account)
        } onChange: { [weak ledger] in
            guard let ledger else { return }
            Task { @MainActor in watch(ledger, key: key, id: id) }
        }
    }

    private static func receivedID(_ intent: Intent, _ model: LedgerModel) -> String? {
        intent.recordID ?? model.newRecordHandoffs.first { $0.preview.id == intent.operationID }?.recordID
    }

    private static func record(_ id: String, _ ledger: LedgerModel) -> Record? {
        ledger.snapshot.records.first { $0["id"]?.stringValue == id }.map(Record.init)
    }

    private static func storageKey(_ ledger: LedgerModel) -> String? {
        ledger.account.map { "obi.reserve.entry-intents." + $0.clientID }
    }

    private static func read(_ key: String) -> [Intent] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Intent].self, from: data)) ?? []
    }

    private static func save(_ intents: [Intent], _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(intents), forKey: key)
    }

    private static func drop(_ id: UUID, _ key: String) {
        save(read(key).filter { $0.operationID != id }, key)
    }
}
