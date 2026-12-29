// 界面上的日期写法，对照 web/src/core/format.ts 的 dayText、momentText 与 core/release-fields.ts 的 releaseDateText。
// 只管显示：存储、排序、输入和导出仍用 YYYY-MM-DD。
import Foundation

public enum LedgerDate {
    /// 「12月15日」，不是今年的带上年份「2025年12月15日」。认不出的原样返回。
    public static func day(_ text: String, now: Date = .now) -> String {
        guard let parts = split(text), parts.count == 3 else { return text }
        let current = Calendar(identifier: .gregorian).component(.year, from: now)
        return (parts[0] == current ? "" : "\(parts[0])年") + "\(parts[1])月\(parts[2])日"
    }

    /// 按给定的今天（YYYY-MM-DD）判断要不要带年份。
    public static func day(_ text: String, today: String) -> String {
        guard let parts = split(text), parts.count == 3, let year = split(today)?.first else { return day(text) }
        return (parts[0] == year ? "" : "\(parts[0])年") + "\(parts[1])月\(parts[2])日"
    }

    /// 带时刻：「12月15日 14:38」。
    public static func moment(_ text: String, now: Date = .now) -> String {
        let day = day(text, now: now), rest = text.dropFirst(10)
        guard day != text, rest.first == "T" || rest.first == " ", rest.count >= 6 else { return day }
        return day + " " + rest.dropFirst().prefix(5)
    }

    /// 发行日期一律带年份，精度不够的只写到月或年：「1999年11月20日」「1999年11月」「1999年」。
    public static func release(_ text: String) -> String {
        guard let parts = split(text) else { return text }
        return zip(parts, ["年", "月", "日"]).map { "\($0)\($1)" }.joined()
    }

    public static func day(_ date: Date, now: Date = .now) -> String { day(local(date), now: now) }

    public static func moment(_ date: Date, now: Date = .now) -> String { moment(local(date), now: now) }

    private static func local(_ date: Date) -> String {
        let part = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%04d-%02d-%02dT%02d:%02d", part.year ?? 0, part.month ?? 0, part.day ?? 0,
                      part.hour ?? 0, part.minute ?? 0)
    }

    /// 年、年月或年月日，每段都是数字才算。
    private static func split(_ text: String) -> [Int]? {
        let pieces = text.prefix(10).split(separator: "-", omittingEmptySubsequences: false)
        let parts = pieces.compactMap { Int($0) }
        guard (1...3).contains(parts.count), parts.count == pieces.count, pieces[0].count == 4,
              pieces.dropFirst().allSatisfy({ $0.count == 2 }) else { return nil }
        return parts
    }
}
