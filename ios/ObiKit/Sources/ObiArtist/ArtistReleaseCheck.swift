// 发行版核对任务的进度、取消和重试，对照 web/src/hooks/useReleaseCheck.ts。
import Foundation

extension ArtistLibrary {
    public enum CheckStatus: Equatable, Sendable {
        case idle, checking(Int), retrying(Int), failed(Int)

        public var label: String? {
            switch self {
            case .idle: nil
            case .checking(let left): "正在按发行版和条码核对 \(left) 张副本…"
            case .retrying(let left): "资料库繁忙，稍后自动重试核对 \(left) 张副本…"
            case .failed(let left): "资料库繁忙，还有 \(left) 张副本没核对发行版，先按专辑名标为待确认。"
            }
        }

        public var canRetry: Bool {
            if case .failed = self { return true }
            return false
        }
    }

    public func retryChecks() { checkRound += 1 }

    public func checkReleases(_ service: ArtistService?, round: Int) async {
        guard round == checkRound, !profileLoading, profile?.isBound == true,
              profile?.identityInvalid == false, let left = verification?.pending, left > 0 else { return }
        guard let service else {
            checkStatus = .failed(left)
            return
        }
        await driveReleaseChecks(round: round, pending: left, fetch: {
            try await service.releaseCheck(name: self.name)
        }, wait: { try await Task.sleep(for: $0) })
    }

    func driveReleaseChecks(
        round: Int, pending: Int,
        fetch: () async throws -> ArtistReleaseChecks, wait: (Duration) async throws -> Void
    ) async {
        let run = UUID()
        runningCheck = run
        var left = pending
        var failures = 0
        let delays: [Duration] = [.seconds(6), .seconds(15), .seconds(30)]
        defer {
            if runningCheck == run && checkRound == round {
                runningCheck = nil
                if !checkStatus.canRetry { checkStatus = .idle }
            }
        }
        while !Task.isCancelled && checkRound == round && runningCheck == run {
            checkStatus = .checking(left)
            do {
                let result = try await fetch()
                guard !Task.isCancelled, checkRound == round, runningCheck == run else { return }
                verification = result
                let progressed = result.pending < left
                left = result.pending
                if left == 0 { return }
                if result.error == nil {
                    guard progressed else { return }
                    failures = 0
                    continue
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, checkRound == round, runningCheck == run else { return }
            }
            if failures == delays.count {
                checkStatus = .failed(left)
                return
            }
            checkStatus = .retrying(left)
            do { try await wait(delays[failures]) }
            catch { return }
            failures += 1
        }
    }
}
