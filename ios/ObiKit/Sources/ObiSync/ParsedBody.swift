// 待发请求正文的解析缓存。正文可带几 MB 的照片，界面每次刷新都重新解析会卡住主线程。
import Foundation
import ObiCore
import Synchronization

/// 随 `PendingOperation` 的各份拷贝共享。正文不可变，解析一次即可；不落盘，不参与相等比较。
final class ParsedBody: Equatable, Sendable {
    private let parsed = Mutex<JSONValue??>(nil)

    static func == (lhs: ParsedBody, rhs: ParsedBody) -> Bool { true }

    func fields(of body: Data) -> JSONValue? {
        parsed.withLock { cached in
            if let cached { return cached }
            let value = (try? JSONValue(data: body)).map(Self.withoutImages)
            cached = .some(value)
            return value
        }
    }

    /// 图片只留下 `data:` 前缀：张数和“这是本机图片”仍可判断，内存里不再多存一份照片。
    private static func withoutImages(_ value: JSONValue) -> JSONValue {
        switch value {
        case .string(let text) where text.utf8.starts(with: "data:".utf8): .string("data:")
        case .array(let items): .array(items.map(withoutImages))
        case .object(let members): .object(members.map { JSONMember($0.key, withoutImages($0.value)) })
        default: value
        }
    }
}
