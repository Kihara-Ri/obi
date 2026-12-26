// 异步恢复同一账本，前后台共享一个读取任务。
import Foundation

public extension AccountSession {
    /// 前台开屏和后台同步使用同一恢复任务；读取期间让出主线程，且不产生第二份模型。
    func restoreAsync() async -> LedgerModel? {
        if let model = state.model { return model }
        if let task = state.restoring { return await task.value }
        guard !state.busy else { return nil }
        state.busy = true
        let task = Task { @MainActor in
            defer { state.restoring = nil; state.busy = false }
            guard let saved = try? await disk.open() else { return nil as LedgerModel? }
            return open(saved)
        }
        state.restoring = task
        return await task.value
    }
}
