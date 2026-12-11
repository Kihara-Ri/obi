// 按 web/src/core/search.ts 的简易假名转写，保留网页能匹配的原有拼法。
import Foundation

enum SearchRomaji {
    private static let kana: [Character: String] = [
        "あ": "a", "い": "i", "う": "u", "え": "e", "お": "o",
        "か": "ka", "き": "ki", "く": "ku", "け": "ke", "こ": "ko",
        "さ": "sa", "し": "shi", "す": "su", "せ": "se", "そ": "so",
        "た": "ta", "ち": "chi", "つ": "tsu", "て": "te", "と": "to",
        "な": "na", "に": "ni", "ぬ": "nu", "ね": "ne", "の": "no",
        "は": "ha", "ひ": "hi", "ふ": "fu", "へ": "he", "ほ": "ho",
        "ま": "ma", "み": "mi", "む": "mu", "め": "me", "も": "mo",
        "や": "ya", "ゆ": "yu", "よ": "yo",
        "ら": "ra", "り": "ri", "る": "ru", "れ": "re", "ろ": "ro",
        "わ": "wa", "ゐ": "i", "ゑ": "e", "を": "wo", "ん": "n",
        "が": "ga", "ぎ": "gi", "ぐ": "gu", "げ": "ge", "ご": "go",
        "ざ": "za", "じ": "ji", "ず": "zu", "ぜ": "ze", "ぞ": "zo",
        "だ": "da", "ぢ": "ji", "づ": "zu", "で": "de", "ど": "do",
        "ば": "ba", "び": "bi", "ぶ": "bu", "べ": "be", "ぼ": "bo",
        "ぱ": "pa", "ぴ": "pi", "ぷ": "pu", "ぺ": "pe", "ぽ": "po",
        "ヴ": "vu", "ぁ": "a", "ぃ": "i", "ぅ": "u", "ぇ": "e", "ぉ": "o",
    ]
    private static let vowels = "aiueo"
    private static let smallVowels: [Character: String] = ["ぁ": "a", "ぃ": "i", "ぅ": "u", "ぇ": "e", "ぉ": "o"]
    private static let glides: [Character: String] = ["ゃ": "a", "ゅ": "u", "ょ": "o"]

    static func transliterate(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            let h = Character((0x30A1...0x30F6).contains(scalar.value) ? UnicodeScalar(scalar.value - 0x60)! : scalar)
            if h == "ー" {
                if let last = result.last, vowels.contains(last) { result.append(last) }
            } else if let vowel = glides[h] {
                if let ending = result.firstMatch(of: /([b-df-hj-np-tv-z]+)[aiueo]$/) {
                    let stem = String(ending.output.1)
                    result.replaceSubrange(ending.range, with: stem + (["sh", "ch", "j"].contains(stem) ? "" : "y") + vowel)
                }
            } else if let vowel = smallVowels[h] {
                if result.firstMatch(of: /[b-df-hj-np-tv-z]+[aiueo]$/) != nil { result.removeLast() }
                result += vowel
            } else {
                result += kana[h] ?? String(h)
            }
        }
        return result
    }
}
