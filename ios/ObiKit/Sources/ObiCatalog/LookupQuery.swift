// 查询识别、最近记录和核对检索词，对照 web/src/core/lookup.ts 与 pages/LookupPage.tsx。
import Foundation
import ObiCore
import ObiEntry

public enum LookupQuery: Equatable, Sendable {
    case barcode(String), catalog(String), text(String)

    public init(_ raw: String) throws {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = text.precomposedStringWithCompatibilityMapping
            .replacingOccurrences(of: "[‐‑‒–—―−]", with: "-", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = normalized.replacingOccurrences(of: #"[\s-]"#, with: "", options: .regularExpression)
        let barcodeLength = [8, 12, 13, 14].contains(digits.utf8.count)
        if barcodeLength && matches(normalized, #"\A[0-9\s-]+\z"#) {
            guard matches(digits, #"\A[0-9]+\z"#) else { throw LookupInputError.characters }
            let error = barcodeError(digits)
            guard error.isEmpty else { throw LookupInputError.barcode(error) }
            self = .barcode(digits)
        } else if Self.isText(normalized) {
            self = .text(text)
        } else {
            guard !text.isEmpty else { throw LookupInputError.empty }
            guard (2...80).contains(text.utf16.count) else { throw LookupInputError.length }
            guard !catalogNumberKey(text).isEmpty else { throw LookupInputError.characters }
            self = .catalog(text)
        }
    }

    private static func isText(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        if !matches(value, #"\A[A-Za-z0-9_ ./+\-]+\z"#) { return true }
        if matches(value, #"(?i)\A[a-z]{1,8} *- *[0-9]{1,10}\z"#) { return false }
        let count = value.split(separator: " ").count
        if !matches(value, "[0-9]") { return count != 1 || !value.contains("-") }
        return count > 2 || value.utf16.count > 20
    }

    public var value: String {
        switch self {
        case .barcode(let value), .catalog(let value), .text(let value): value
        }
    }

    var triesTextAfterMiss: Bool {
        if case .catalog(let value) = self { return matches(value, "[A-Za-z]{3}") }
        return false
    }

    public var itemLabel: String {
        switch self {
        case .barcode: "条码"
        case .catalog: "编号"
        case .text: "专辑名 / 艺人名"
        }
    }
}

public enum LookupInputError: LocalizedError, Equatable {
    case empty, length, characters, barcode(String)

    public var errorDescription: String? {
        switch self {
        case .empty: "请输入条码或唱片编号"
        case .length: "唱片编号需 2–80 个字符"
        case .characters: "唱片编号包含不支持的字符"
        case .barcode(let message): message
        }
    }
}

public enum LookupRecent {
    public static let limit = 8

    public static func decode(_ data: Data) -> [String] {
        guard let entries = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return [] }
        return Array(entries.compactMap { $0 as? String }.prefix(limit))
    }

    public static func adding(_ value: String, to list: [String]) -> [String] {
        Array(([value] + list.filter { !$0.utf8.elementsEqual(value.utf8) }).prefix(limit))
    }

    public static func encode(_ entries: [String]) -> Data {
        (try? JSONEncoder().encode(Array(entries.prefix(limit)))) ?? Data()
    }
}

public struct VerificationSearch: Equatable, Sendable {
    public let input: String
    public let fallback: String

    public init(record: Record) {
        let code = lookupBarcodeDigits(record.releaseInfo?.barcode ?? "")
        fallback = "\(displayReleaseTitle(record.title ?? "")) \(record.artist ?? "")"
        input = code.count >= 8 ? code : fallback
    }
}

func lookupBarcodeDigits(_ value: String) -> String {
    value.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
}

private func matches(_ value: String, _ pattern: String) -> Bool {
    value.range(of: pattern, options: .regularExpression) != nil
}
