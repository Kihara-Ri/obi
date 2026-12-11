// 隔离无法安全发送的队列，并保留待人工恢复的原始文件。
import Foundation

enum QuarantinedOutbox {
    static func validate(_ items: [PendingOperation]) throws {
        guard Set(items.map(\.id)).count == items.count,
              items.allSatisfy({ IdempotentWrites.supported.contains($0.path) })
        else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "待发队列的标识或路径无效"))
        }
    }

    static func archives(in directory: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).filter {
            $0.hasPrefix("outbox.corrupt-") && $0.hasSuffix(".json")
        }
    }

    static func archiveActiveQueue(in directory: URL) throws -> String {
        let timestamp = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let archive = "outbox.corrupt-\(timestamp)-\(UUID().uuidString).json"
        try FileManager.default.moveItem(
            at: directory.appending(path: "outbox.json"), to: directory.appending(path: archive)
        )
        return archive
    }

    static func retainAfterSignOut(in directory: URL) throws {
        let archives = try archives(in: directory)
        guard !archives.isEmpty else { return }
        // 损坏队列无法向退出界面报告待发数量，保留原字节供后续人工核对。
        let retained = directory.appending(path: "quarantined-outbox")
        let files = FileManager.default
        try files.createDirectory(at: retained, withIntermediateDirectories: true)
        for name in archives {
            try files.moveItem(at: directory.appending(path: name), to: retained.appending(path: name))
        }
    }
}
