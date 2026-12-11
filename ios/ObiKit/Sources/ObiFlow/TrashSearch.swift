// 回收站检索词、转写与排序评分，对照 web/src/core/search.ts。
import Foundation
import ObiCore

enum TrashSearch {
    static func score(_ record: Record, query: String) -> Decimal {
        if query.wholeMatch(of: /[0-9]{6}[a-z]?-?[0-9]{2,3}/) != nil {
            return normalize(record.label ?? "") == normalize(query) ? 2 : 0
        }
        let artist = record.artist ?? ""
        let fields = [record.title, record.artist, record.label, record.storage,
                      record.location, record.note, aliases[artist.trimmingCharacters(in: .whitespacesAndNewlines)]]
        let haystack = fields.compactMap { $0 }.filter { !$0.isEmpty }.map(expanded).joined(separator: " ")
        let terms = query.split(whereSeparator: \.isWhitespace).map { normalize(String($0)) }
        guard !terms.isEmpty else { return 0 }
        var total: Decimal = 0
        for term in terms {
            let score = termScore(term, in: haystack)
            guard score > 0 else { return 0 }
            total += score
        }
        return total / Decimal(terms.count) + (query == normalize(record.title ?? "") ? Decimal(5) / 10 : 0)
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
                if let match = out.firstMatch(of: /[b-df-hj-np-tv-z][aiueo]$/) {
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
