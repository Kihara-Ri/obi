// 让汇率重试测试推进业务时间，保留 Task 的实际取消语义。
import Foundation
@testable import ObiSync
import Testing

@MainActor
final class RateTestClock {
    private let epoch = Date(timeIntervalSince1970: 1_800_000_000)
    private var elapsed: TimeInterval = 0
    private(set) var deadlines: [Date] = []
    var now: Date { epoch.addingTimeInterval(elapsed) }

    var timing: LedgerRatePreparation.Timing {
        .init(now: { self.now }, sleepUntil: { deadline in
            self.deadlines.append(deadline)
            while self.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        })
    }

    func advance(to elapsed: TimeInterval) { self.elapsed = elapsed }

    func deadlineReached(_ elapsed: TimeInterval) -> Bool {
        deadlines.contains { abs($0.timeIntervalSince(epoch) - elapsed) < 0.001 }
    }
}

@MainActor
func rateEventually(_ condition: () -> Bool) async throws {
    let limit = ContinuousClock.now + .seconds(3)
    while !condition(), ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(5)) }
    try #require(condition())
}
