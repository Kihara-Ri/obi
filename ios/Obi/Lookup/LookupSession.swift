// 查询任务取消、待核对会话和写队列反馈，对照 web/src/pages/{LookupPage,confirmRelease}.tsx/.ts。
import Foundation
import Observation
import ObiCatalog
import ObiCore
import ObiEntry
import ObiNetwork
import ObiSync

@MainActor @Observable
final class LookupSession {
    let ledger: LedgerModel
    let service: LookupService

    private(set) var result: LookupResult?
    private(set) var searchError: String?
    private(set) var searching: LookupQuery?
    private(set) var target: Record?
    private(set) var submitting = false
    private(set) var feedback: Feedback?
    var prefill: LookupEntrySelection?

    @ObservationIgnored private var searchTask: Task<Void, Never>?

    init(ledger: LedgerModel) {
        self.ledger = ledger
        service = LookupService(entry: entryCatalog(ledger: ledger))
    }

    var records: [Record] { ledger.snapshot.records.map(Record.init) }
    var operations: [PendingOperation] {
        ledger.pending.filter { ReleaseVerification.target(path: $0.path, body: $0.body) != nil }
    }

    var verificationLocked: Bool {
        if submitting { return true }
        guard let target else { return false }
        guard let id = target.id, target.revision != nil else { return true }
        // 已经排队的核对仍由同一副本 revision 和待处理队列负责。
        return operations.contains { ReleaseVerification.target(path: $0.path, body: $0.body) == id }
    }

    func search(_ raw: String, medium: LookupMedium, fallback: String? = nil,
                onFound: @escaping (LookupResult, String) -> Void) {
        clearSearch()
        do {
            let query = try LookupQuery(raw)
            searching = query
            searchTask = Task { [weak self, service] in
                do {
                    let result = try await service.search(query, medium: medium, fallback: fallback) { [weak self] next in
                        await self?.showSearchStage(next)
                    }
                    try Task.checkCancellation()
                    self?.result = result
                    self?.searching = nil
                    onFound(result, query.value)
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.searching = nil
                    let message = (error as? APIError) == .timedOut ? "查询超时，请稍后重试" : error.localizedDescription
                    self?.searchError = message
                    self?.announce(message, success: false, showMessage: false)
                }
            }
        } catch {
            searchError = error.localizedDescription
            announce(error.localizedDescription, success: false, showMessage: false)
        }
    }

    private func showSearchStage(_ next: LookupQuery) {
        if !Task.isCancelled { searching = next }
    }

    func cancelSearch() {
        searchTask?.cancel()
        searchTask = nil
        searching = nil
    }

    func clearSearch() {
        cancelSearch()
        result = nil
        searchError = nil
    }

    func setTarget(_ record: Record?) { target = record }

    func adopt(_ selection: LookupEntrySelection) {
        if let target {
            submit { try ReleaseVerification.bind(selection.candidate, details: selection.details,
                                                   to: target, medium: selection.medium) }
        } else {
            prefill = selection
        }
    }

    func markHandled() {
        guard let target else { return }
        submit { try ReleaseVerification.markHandled(target) }
    }

    private func submit(_ change: () throws -> RecordChange) {
        guard !verificationLocked, let target else { return }
        let title = displayReleaseTitle(target.title ?? "")
        do {
            let request = try change()
            submitting = true
            Task {
                defer { submitting = false }
                do {
                    try await ledger.enqueue(path: request.path, body: request.body,
                                             summary: "\(request.summary) · \(title)")
                    setTarget(nil)
                    clearSearch()
                    announce("已排队", clearsInput: true)
                } catch {
                    announce(error.localizedDescription, success: false)
                }
            }
        } catch {
            announce(error.localizedDescription, success: false)
        }
    }

    func announce(_ message: String, success: Bool = true, showMessage: Bool = true, clearsInput: Bool = false) {
        feedback = .init(message: message, success: success, showMessage: showMessage, clearsInput: clearsInput)
    }

    func dismissFeedback(_ id: UUID) {
        if feedback?.id == id { feedback = nil }
    }

    struct Feedback: Equatable, Identifiable {
        let id = UUID()
        let message: String
        let success: Bool
        let showMessage: Bool
        let clearsInput: Bool
    }
}

struct LookupEntrySelection: Identifiable {
    let candidate: ReleaseCandidate
    let details: JSONValue
    let medium: LookupMedium
    var id: String { candidate.id }
}
