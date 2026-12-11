// 按操作匹配待发及拒绝状态，对照 web/src/forms/shared.ts 和 RollbackBlockers.tsx。
import Foundation
import ObiCore
import ObiSync

enum FlowQueuePresentation: Equatable {
    case waiting, rejected, empty

    init(_ operations: [PendingOperation]) {
        self = if operations.contains(where: { $0.state != .waiting }) { .rejected }
        else if !operations.isEmpty { .waiting }
        else { .empty }
    }

    static func operations(
        _ pending: [PendingOperation], paths: Set<String>, id: String? = nil, action: String? = nil
    ) -> [PendingOperation] {
        pending.filter { operation in
            guard paths.contains(operation.path) else { return false }
            guard id != nil || action != nil else { return true }
            guard let body = try? JSONValue(data: operation.body),
                  action == nil || body["action"]?.stringValue == action else { return false }
            guard let id else { return true }
            return body["id"]?.stringValue == id || body["ids"]?.arrayValues?.contains(.string(id)) == true
                || body["entries"]?.arrayValues?.contains(where: { $0["id"]?.stringValue == id }) == true
        }
    }

    static func rejection(_ operations: [PendingOperation]) -> String? {
        for operation in operations.reversed() {
            if case .needsAttention(_, let message) = operation.state { return message }
        }
        return nil
    }
}
