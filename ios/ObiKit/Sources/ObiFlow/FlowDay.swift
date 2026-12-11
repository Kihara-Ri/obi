// 日历日校验和展示，对照 web/src/forms/fields.tsx、web/src/core/format.ts 与 domain.py。
import Foundation

/// 运输表单使用的本地日历日期。
public enum FlowDay {
    /// 返回设备所处时区的今天，格式为 YYYY-MM-DD。
    public static func today(now: Date = .now, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    static func validate(_ value: String, name: String) throws {
        guard parse(value) != nil else {
            throw FlowValidationError(.date, "\(name)格式应为 YYYY-MM-DD")
        }
    }

    static func days(from start: String?, to end: String?) -> Int? {
        guard let start = parse(start), let end = parse(end) else { return nil }
        return utc.dateComponents([.day], from: start, to: end).day
    }

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private static func parse(_ value: String?) -> Date? {
        guard let value, value.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil else { return nil }
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, parts[0] > 0 else { return nil }
        let fields = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard fields.isValidDate(in: utc) else { return nil }
        return utc.date(from: fields)
    }
}
