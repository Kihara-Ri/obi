// 移植 web/src/core/search.ts 的 searchScore > 0 与 TradesPage.tsx 的副本搜索。
import Foundation
import ObiCore

/// 网页交易搜索，匹配关联副本，同一张必须命中所有词。
public struct TradeSearch: Sendable {
    private let query: String
    private let terms: [String]
    private let exactLabel: Bool

    /// 转小写并去掉首尾空白，和交易记录页一致。
    public init(_ query: String) {
        self.query = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        terms = Self.words(self.query).map(Self.norm)
        exactLabel = self.query.wholeMatch(of: /[0-9]{6}[a-z]?-?[0-9]{2,3}/) != nil
    }

    /// 空白查询不筛选交易。
    public var isEmpty: Bool { query.isEmpty }

    /// 检索标题、艺人、编号、存放位置、买入渠道和副本备注。
    public func matches(_ record: Record) -> Bool {
        if isEmpty { return true }
        if exactLabel { return Self.norm(record.label ?? "") == Self.norm(query) }
        let alias = record.artist.flatMap { Self.aliases[$0.trimmingCharacters(in: .whitespacesAndNewlines)] }
        let fields = [record.title, record.artist, record.label, record.storage, record.location, record.note, alias]
        let haystack = fields.compactMap(\.nonEmpty).map(Self.haystack).joined(separator: " ")
        let words = Self.words(haystack)
        return terms.allSatisfy { term in
            if term.isEmpty || haystack.contains(term) { return true }
            guard term.utf16.count >= 4 else { return false }
            return words.contains { $0.utf16.count >= 4 && Self.near(term, $0) } || Self.near(term, haystack)
        }
    }

    private static let aliases = [
        "王菲": "faye wong", "中島みゆき": "miyuki nakajima", "山下達郎": "tatsuro yamashita",
        "宇多田ヒカル": "utada hikaru", "スピッツ": "spitz", "ゆず": "yuzu",
    ]

    private static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func norm(_ text: String) -> String {
        String(text.lowercased().filter { !$0.isWhitespace && !"·・'’\"「」『』【】()[]（）~〜-—_".contains($0) })
    }

    private static func haystack(_ text: String) -> String {
        let lower = text.lowercased()
        let roman = SearchRomaji.transliterate(text)
        let acronym = text.precomposedStringWithCompatibilityMapping.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .filter { $0.contains { "abcdefghijklmnopqrstuvwxyz".contains($0) } }
        return lower + (roman == lower ? "" : " " + roman.lowercased())
            + (acronym.count > 1 ? " " + String(acronym.compactMap(\.first)) : "")
    }

    private static func near(_ a: String, _ b: String) -> Bool {
        // 网页阈值 0.72。用整数比较 UTF-16 编辑距离，避免浮点与 Swift 字素计数差异。
        let a = Array(a.utf16), b = Array(b.utf16)
        let limit = max(a.count, b.count) * 28 / 100
        guard abs(a.count - b.count) <= limit else { return false }
        var previous = Array(0...b.count)
        for (i, lhs) in a.enumerated() {
            var row = [i + 1]
            for (j, rhs) in b.enumerated() {
                row.append(min(previous[j + 1] + 1, row[j] + 1, previous[j] + (lhs == rhs ? 0 : 1)))
            }
            previous = row
        }
        return previous[b.count] <= limit
    }
}
