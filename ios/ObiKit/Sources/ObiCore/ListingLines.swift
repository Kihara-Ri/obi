// 上架旧稿的展示与复制共用分行规则，对照 web/src/core/listing-lines.ts。
import Foundation

public func listingLines(_ body: String) -> [String] {
    let items = /^(?:厂牌|编号|唱片编号|规格|收录|曲目|包装|附件|附赠|附有|附图|侧标|这份|品相|盘面|碟面|盒面|歌词本|制造地|(?:日本|德国|美国|英国|中国|韩国|法国|台湾|香港)制造|\d+\s*(?:CD|DVD|LP)(?![a-zA-Z0-9_]))/.ignoresCase()
    let pairs = Dictionary(uniqueKeysWithValues: zip("《「『（(【“", "》」』）)】”"))
    var lines = [String]()
    func append(_ part: Substring) {
        let text = part.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { lines.append(text) }
    }
    for line in body.split(whereSeparator: \.isNewline) {
        var stack = [Character]()
        var start = line.startIndex
        for i in line.indices {
            let c = line[i]
            if let end = pairs[c] { stack.append(end) }
            else if stack.last == c { stack.removeLast() }
            guard stack.isEmpty else { continue }
            let next = line.index(after: i)
            let comma = "，,".contains(c) && line[next...].drop(while: \.isWhitespace).prefixMatch(of: items) != nil
            guard comma || "。；！？".contains(c) else { continue }
            append(line[start..<(comma ? i : next)])
            start = next
        }
        append(line[start...])
    }
    return lines
}
