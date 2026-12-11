// 库存和回收站检索，对照 web/src/core/search.ts，库存也保留原生唱片编号与条码入口。
import Foundation
import ObiCore

public struct ShelfSearch: Sendable {
    private let query: String
    private let terms: [String]
    private let exactLabel: String?
    private let includeCatalogCodes: Bool

    public init(_ input: String, includeCatalogCodes: Bool = true) {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.query = query
        self.terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        self.includeCatalogCodes = includeCatalogCodes
        let key = includeCatalogCodes ? Self.normalizedCode(query) : query
        exactLabel = key.wholeMatch(of: /[0-9]{6}[a-z]?-?[0-9]{2,3}/) != nil ? key : nil
    }

    public var isEmpty: Bool { terms.isEmpty }

    public func score(_ record: Record) -> Decimal? {
        if isEmpty { return 1 }
        if let exactLabel {
            let label = record.label ?? ""
            let key = includeCatalogCodes ? Self.normalizedCode(label) : Self.normalize(label)
            return key == Self.normalize(exactLabel) ? 2 : nil
        }
        let artist = record.artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fields = [record.title, record.artist, record.label, record.storage,
                      record.location, record.note, Self.aliases[artist]]
        let info = record.releaseInfo
        let codes = includeCatalogCodes
            ? ([record.label, info?.catalogNumber, info?.barcode].compactMap { $0 } + (info?.barcodes ?? []))
                .map(Self.normalizedCode)
            : []
        var haystack: String?
        var total: Decimal = 0
        for term in terms {
            let normalized = Self.normalize(term)
            if nativeMatch(term, fields: fields, codes: codes) {
                total += 1
                continue
            }
            let text = haystack ?? fields.compactMap { $0 }.filter { !$0.isEmpty }
                .map(Self.expanded).joined(separator: " ")
            haystack = text
            let score = Self.termScore(normalized, in: text)
            guard score > 0 else { return nil }
            total += score
        }
        return total / Decimal(terms.count) + (query == Self.normalize(record.title ?? "") ? Decimal(5) / 10 : 0)
    }

    private func nativeMatch(_ term: String, fields: [String?], codes: [String]) -> Bool {
        guard includeCatalogCodes else { return false }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        if fields.contains(where: { $0?.range(of: term, options: options) != nil }) { return true }
        let key = Self.normalizedCode(term)
        return !key.isEmpty && codes.contains { $0.contains(key) }
    }

    private static func normalizedCode(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .filter { $0.isLetter || $0.isNumber }
    }

    private static let aliases = [
        "王菲": "faye wong", "中島みゆき": "miyuki nakajima", "山下達郎": "tatsuro yamashita",
        "宇多田ヒカル": "utada hikaru", "スピッツ": "spitz", "ゆず": "yuzu",
    ]

    private static let kana: [Character: String] = {
        let rows = [
            ("あいうえお", "a i u e o"), ("かきくけこ", "ka ki ku ke ko"),
            ("さしすせそ", "sa shi su se so"), ("たちつてと", "ta chi tsu te to"),
            ("なにぬねの", "na ni nu ne no"), ("はひふへほ", "ha hi fu he ho"),
            ("まみむめも", "ma mi mu me mo"), ("やゆよ", "ya yu yo"), ("らりるれろ", "ra ri ru re ro"),
            ("わゐゑをん", "wa wi we wo n"), ("がぎぐげご", "ga gi gu ge go"),
            ("ざじずぜぞ", "za ji zu ze zo"), ("だぢづでど", "da ji zu de do"),
            ("ばびぶべぼ", "ba bi bu be bo"), ("ぱぴぷぺぽ", "pa pi pu pe po"), ("ヴ", "vu"),
        ]
        return Dictionary(uniqueKeysWithValues: rows.flatMap { kana, latin in
            zip(kana, latin.split(separator: " ").map(String.init)).map { ($0, $1) }
        })
    }()

    private static func normalize(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace && !"·・'’\"「」『』【】()[]（）~〜-—_".contains($0) }
    }

    private static func expanded(_ text: String) -> String {
        let lower = text.lowercased()
        let roman = romaji(text)
        let words = text.precomposedStringWithCompatibilityMapping.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.contains { ("a"..."z").contains($0) } }
        let acronym = words.count > 1 ? " " + String(words.compactMap(\.first)) : ""
        return lower + (roman != lower ? " " + roman.lowercased() : "") + acronym
    }

    private static func romaji(_ text: String) -> String {
        let vowels = "aiueo"
        let small: [Character: Character] = ["ぁ": "a", "ぃ": "i", "ぅ": "u", "ぇ": "e", "ぉ": "o"]
        let glide: [Character: String] = ["ゃ": "a", "ゅ": "u", "ょ": "o"]
        var out = ""
        for scalar in text.unicodeScalars {
            let hiragana = (0x30A1...0x30F6).contains(scalar.value) ? Unicode.Scalar(scalar.value - 0x60) ?? scalar : scalar
            let char = Character(hiragana)
            if char == "ー" {
                if let last = out.last, vowels.contains(last) { out.append(last) }
            } else if let tail = glide[char] {
                guard let match = out.firstMatch(of: /([b-df-hj-np-tv-z]+)[aiueo]$/) else { continue }
                let lead = String(match.1)
                let join = ["sh", "ch", "j"].contains(lead) ? "" : "y"
                out.replaceSubrange(match.range, with: lead + join + tail)
            } else if let vowel = small[char] {
                if let match = out.firstMatch(of: /[b-df-hj-np-tv-z]+[aiueo]$/) {
                    out.remove(at: out.index(before: match.range.upperBound))
                }
                out.append(vowel)
            } else {
                out += kana[char] ?? String(scalar)
            }
        }
        return out
    }

    private static func termScore(_ term: String, in haystack: String) -> Decimal {
        if term.isEmpty || haystack.contains(term) { return 1 }
        let query = Array(term.utf16)
        guard query.count >= 4 else { return 0 }
        let threshold = Decimal(72) / 100
        for word in haystack.split(whereSeparator: \.isWhitespace) where word.utf16.count >= 4 {
            let score = similarity(query, Array(word.utf16))
            if score >= threshold { return score * 9 / 10 }
        }
        let score = similarity(query, Array(haystack.utf16))
        return score >= threshold ? score * 75 / 100 : 0
    }

    private static func similarity(_ a: [UInt16], _ b: [UInt16]) -> Decimal {
        let length = max(a.count, b.count)
        guard min(a.count, b.count) * 100 >= length * 72 else { return 0 }
        var previous = Array(0...b.count)
        for (i, char) in a.enumerated() {
            var row = [i + 1]
            for (j, other) in b.enumerated() {
                row.append(min(previous[j + 1] + 1, row[j] + 1, previous[j] + (char == other ? 0 : 1)))
            }
            previous = row
        }
        return Decimal(length - previous[b.count]) / Decimal(length)
    }
}
