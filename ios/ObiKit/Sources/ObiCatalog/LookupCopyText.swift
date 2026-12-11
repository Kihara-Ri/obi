// 剪贴板文字逐字段对齐 web/src/core/lookup-text.ts、release-text.ts 和 tracklist.ts。
import ObiCore
import ObiEntry

public enum LookupCopyText {
    private static let labels = [
        ("catalogNumber", "唱片编号"), ("barcode", "条码"), ("label", "厂牌"), ("country", "发行地区"),
        ("releaseDate", "本版发行日期"), ("packaging", "包装"), ("edition", "版次 / 版本说明"),
        ("format", "介质"), ("discCount", "碟数"),
    ]

    public static func release(_ candidate: ReleaseCandidate, info: JSONValue, owned: String = "") -> String {
        var lines = ["\(candidate.artist) - \(candidate.title)"]
        for (key, label) in labels {
            if let value = info[key]?.stringValue, !value.isEmpty { lines.append("\(label)：\(value)") }
        }
        let url = candidate.url.isEmpty ? "" : " " + candidate.url
        lines.append("资料来源：\(sourceName(candidate.releaseInfo))\(url)")
        if !owned.isEmpty { lines.append("我的收藏：\(owned)") }
        let discs = ReleaseInfo(info).trackDiscs
        for disc in discs {
            lines += ["", discs.count > 1 ? disc.label(reference: false) : "曲目"]
            for track in disc.tracks {
                let time = track.duration.map { " (\($0))" } ?? ""
                lines.append("\(track.number ?? String(track.position)). \(track.title)\(time)")
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func question(_ body: String, info: JSONValue) -> String {
        let medium: String = switch reportedMedium(info) {
        case .cd: " CD "
        case .vinyl: "黑胶"
        case .other: "唱片"
        case nil: ""
        }
        return "下面是我查到的一份\(medium)发行版资料。"
            + "请介绍这张专辑和这个具体版本（收录内容、与其他版次的区别、值不值得收），"
            + "不确定或资料里没有的地方请直接说明，不要编造。\n\n" + body
    }
}
