// 按同步快照准备缺失汇率，合并重试定时器，准备后由账本重新拉取成本。
import Foundation
import ObiCore
import ObiNetwork

@MainActor
final class LedgerRatePreparation {
    struct Timing {
        var now: @MainActor () -> Date = { Date() }
        var sleepUntil: @MainActor (Date) async throws -> Void = { deadline in
            try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
        }
    }

    private struct Attempt {
        let allowedAt: Date
        let retryAt: Date
    }

    private static let throttle: TimeInterval = 300
    private static let timerMargin: TimeInterval = 0.1

    private weak var ledger: LedgerModel?
    var timing = Timing()
    var isActive = true
    private var preparing: (key: [String], task: Task<Void, Never>)?
    private var wake: Task<Void, Never>?
    private var wakeAt: Date?
    private var prepareRetry: Date?
    private var serverRetry: Date?
    private var attempts: [[String]: Attempt] = [:]

    init(ledger: LedgerModel) { self.ledger = ledger }

    func didPull() {
        guard isActive, let ledger, let client = ledger.apiClient else { return }
        let service = ledger.snapshot.rateService
        let now = timing.now()
        serverRetry = Self.retryDate(service?["retryAt"], now: now)
        attempts = attempts.filter { $0.value.retryAt > now }

        let dates = service?["neededDates"]?.arrayValues?.compactMap(\.stringValue) ?? []
        if dates.isEmpty {
            prepareRetry = nil
        } else if preparing == nil {
            let key = dates.sorted()
            if let attempt = attempts[key], now < attempt.allowedAt {
                prepareRetry = attempt.retryAt
            } else {
                prepareRetry = nil
                let allowedAt = now.addingTimeInterval(Self.throttle)
                attempts[key] = Attempt(allowedAt: allowedAt, retryAt: allowedAt.addingTimeInterval(Self.timerMargin))
                let task = Task { [weak self] in
                    do {
                        try Task.checkCancellation()
                        let body = try JSONEncoder().encode(["dates": dates])
                        _ = try await client.post("/api/rates/prepare", body: body)
                        guard !Task.isCancelled, let self else { return }
                        preparing = nil
                        self.ledger?.scheduleRateRefresh()
                    } catch {
                        guard !Task.isCancelled, let self else { return }
                        preparing = nil
                        // 授权失效已由共享客户端通知账本，等用户重新授权。
                        if case APIError.requiresLogin = error { return }
                        let deadline = Self.retryAfter(timing.now())
                        attempts[key] = Attempt(allowedAt: deadline, retryAt: deadline)
                        prepareRetry = deadline
                        armTimer()
                    }
                }
                preparing = (key, task)
            }
        }
        armTimer()
    }

    func pullFailed() {
        guard isActive else { return }
        prepareRetry = Self.retryAfter(timing.now())
        armTimer()
    }

    func cancel(reset: Bool = false) {
        if reset { attempts.removeAll() }
        if let preparing {
            attempts[preparing.key] = nil
            preparing.task.cancel()
        }
        preparing = nil
        wake?.cancel()
        wake = nil
        wakeAt = nil
        prepareRetry = nil
        serverRetry = nil
    }

    private func armTimer() {
        let deadline = [prepareRetry, serverRetry].compactMap { $0 }.min()
        guard deadline != wakeAt else { return }
        wake?.cancel()
        wakeAt = deadline
        wake = deadline.map { deadline in
            Task { [weak self, timing] in
                do { try await timing.sleepUntil(deadline) }
                catch { return }
                guard !Task.isCancelled, let self else { return }
                wake = nil
                wakeAt = nil
                let now = max(deadline, timing.now())
                if let prepareRetry, prepareRetry <= now { self.prepareRetry = nil }
                if let serverRetry, serverRetry <= now { self.serverRetry = nil }
                ledger?.scheduleRateRefresh()
            }
        }
    }

    private static func retryDate(_ value: JSONValue?, now: Date) -> Date? {
        guard case .number(let raw) = value, let seconds = TimeInterval(raw), seconds.isFinite else { return nil }
        let deadline = Date(timeIntervalSince1970: seconds)
        return deadline > now ? deadline.addingTimeInterval(timerMargin) : nil
    }

    private static func retryAfter(_ now: Date) -> Date {
        now.addingTimeInterval(throttle + timerMargin)
    }
}
