// 录入表单的离线判断。
import Network
import Observation

@MainActor @Observable
final class EntryReachability {
    private let monitor = NWPathMonitor()
    private(set) var offline = false

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let offline = path.status == .unsatisfied
            Task { @MainActor [weak self] in self?.offline = offline }
        }
        monitor.start(queue: DispatchQueue(label: "obi.entry.reachability"))
    }

    deinit { monitor.cancel() }
}
