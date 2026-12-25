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
        guard LedgerModules(modules: ledger.tables.modules).acquisition, PurchaseDraft.read(ledger.snapshot).contains(where: { $0.id == draft.id }),
              ReserveQueue.draft(ledger, id: draft.id) == nil else { throw ReserveSubmissionError.draftChanged }
        return try entry.save(purchaseDraftID: draft.id)
    }

    static func enqueue(_ request: Request, context: ReserveEntryContext?, ledger: LedgerModel,
                        entry: RecordDraft, allowsWaiting: Bool) async throws -> ReserveMatch? {
        let doc = ReserveLedger(ledger.snapshot)
        let trading = LedgerModules(modules: ledger.tables.modules).trading
        if case .wanted(let target) = context {
            guard trading else { throw ReserveSubmissionError.tradingDisabled }
            guard ReserveQueue.reserve(ledger) == nil else { throw ReserveSubmissionError.revisionPending }
            guard let current = doc.targets.first(where: { $0.id == target.id && $0.personID == target.personID }),
                  current.item == target.item, current.item.isUnlinked else { throw ReserveSubmissionError.selectionChanged }
            let followUp = try ReserveAction.found(current, recordID: nil).request(revision: doc.revision)
            try await ledger.enqueue(path: request.path, body: request.body, summary: request.summary,
                                     reservationLink: .selected(body: followUp.body, summary: followUp.summary))
            return nil
        }
        let wasOffline = ledger.phase == .offline || ledger.phase == .needsLogin
        let id = UUID()
        var suggest = trading && ReserveRules.match(in: doc, title: entry.title, artist: entry.artist) != nil
        if case .draft(let draft) = context, draft.wantedItemID != nil { suggest = false }
        let inForm = suggest && allowsWaiting && !wasOffline
        if inForm { _ = ledger.claimRecordMatch(id) }
        do {
            try await ledger.enqueue(path: request.path, body: request.body, summary: request.summary,
                                     operationID: id, reservationLink: suggest ? .suggestion : nil,
                                     allowUndo: context == nil && !suggest)
        } catch {
            ledger.releaseRecordMatch(id)
            throw error
        }
        guard inForm else { return nil }
        if ledger.phase != .offline, ledger.phase != .needsLogin { await ledger.refresh() }
        if let match = resume(in: ledger, matchingOperation: id) { return match }
        ledger.releaseRecordMatch(id)
        return nil
    }

    static func queued(in ledger: LedgerModel) -> [PendingOperation] {
        guard let key = storageKey(ledger) else { return [] }
        let ids = Set(read(key).filter { $0.personID != nil }.map(\.operationID))
        return ledger.pending.filter { ($0.reservationLink != nil && $0.reservationLink != .suggestion)
            || $0.state == .missingRecordID || ids.contains($0.id) }
    }

    static func resume(in ledger: LedgerModel, matchingOperation: UUID? = nil) -> ReserveMatch? {
        guard LedgerModules(modules: ledger.tables.modules).trading, let key = storageKey(ledger) else { return nil }
        for op in ledger.pending where matchingOperation == nil || matchingOperation == op.id {
            guard case .awaitingReservationMatch(let recordID) = op.state, let record = record(recordID, ledger) else { continue }
            let doc = ReserveLedger(ledger.snapshot)
            guard let target = ReserveRules.match(in: doc, title: record.title ?? "", artist: record.artist ?? ""),
                  ReserveRules.canAssociate(record, to: target, in: doc) else {
                Task { await ledger.discard(op.id) }
                continue
            }
            guard matchingOperation == op.id || ledger.claimRecordMatch(op.id) else { continue }
            return ReserveMatch(target: target, recordID: recordID, operationID: op.id)
        }
        // 早期工作树安装的应用将未完成的关联意图保存在偏好设置中。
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
              target.item == match.target.item,
              let record = record(match.recordID, ledger),
              ReserveRules.canAssociate(record, to: target, in: doc) else { throw ReserveSubmissionError.selectionChanged }
        if let id = match.operationID {
            guard LedgerModules(modules: ledger.tables.modules).trading else { throw ReserveSubmissionError.tradingDisabled }
            guard ReserveQueue.reserve(ledger) == nil else { throw ReserveSubmissionError.revisionPending }
            let next = try ReserveAction.found(target, recordID: nil).request(revision: doc.revision)
            try await ledger.confirmRecordMatch(id, linkBody: next.body, summary: next.summary)
        } else {
            try await ReserveQueue.enqueue(ledger, .found(target, recordID: match.recordID), revision: doc.revision)
        }
    }

    private struct Intent: Codable {
        let operationID: UUID
        let personID: String?
        let itemID: String?
        var recordID: String?
        var deferred: Bool
    }

    private static func watch(_ ledger: LedgerModel, key: String, id: UUID) {
        guard storageKey(ledger) == key, LedgerModules(modules: ledger.tables.modules).trading,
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
        ledger.tables.firstCopy(matching: id)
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
