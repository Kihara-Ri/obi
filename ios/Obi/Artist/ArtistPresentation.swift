// 艺人页展示文案和状态，对照 web/src/components/{ArtistProfile,ArtistResolution,ArtistCatalog/WorkDetail}.tsx。
import Foundation
import ObiArtist
import ObiCore
import ObiEntry
import ObiSync

enum ArtistPresentation {
    struct Badge: Equatable {
        let title: String
        let icon: String
        let accessibility: String
    }

    static func acknowledged(_ previous: [PendingOperation], remaining: [PendingOperation]) -> [PendingOperation] {
        let remainingIDs = Set(remaining.map(\.id))
        return previous.filter { $0.state == .waiting && !remainingIDs.contains($0.id) }
    }

    static func visibleGenres(_ genres: [String], expanded: Bool) -> [String] {
        expanded ? genres : Array(genres.prefix(6))
    }

    static func badge(_ work: ArtistOwnership.Work) -> Badge? {
        if work.wasOwned { return Badge(title: "曾收藏", icon: "arrow.uturn.backward", accessibility: "曾收藏") }
        let count = work.copies.count
        if count > 0 { return Badge(title: "\(count) 张", icon: "checkmark", accessibility: "已收藏 \(count) 张") }
        if !work.pending.isEmpty { return Badge(title: "待确认", icon: "questionmark", accessibility: "待确认") }
        return nil
    }

    static func filterTitle(_ filter: ArtistWorkFilter, ownership: ArtistOwnership) -> String {
        switch filter {
        case .all: "全部"
        case .owned: "已收藏 \(ownership.ownedCount)"
        case .pending: "待确认 \(ownership.pendingCount)"
        }
    }

    static func filterEnabled(_ filter: ArtistWorkFilter, selected: ArtistWorkFilter,
                              ownership: ArtistOwnership) -> Bool {
        switch filter {
        case selected, .all: true
        case .owned: ownership.ownedCount > 0
        case .pending: ownership.pendingCount > 0
        }
    }

    static func emptyCategory(_ filter: ArtistWorkFilter) -> String {
        switch filter {
        case .all: "当前分类暂无收录作品。"
        case .owned: "这个分类里还没有收藏。"
        case .pending: "这个分类里没有待确认的副本。"
        }
    }

    static func checkQuestion(title: String, count: Int) -> String {
        "\(count > 1 ? "这几张" : "这张")是《\(title)》吗？"
    }

    static func checkReason(_ item: ArtistOwnership.Suggestion) -> String {
        if item.changed { return "改过名或换过艺人，需重新确认" }
        switch item.check {
        case "unchecked": return "专辑名对上了，发行版还在核对"
        case "ambiguous": return "条码对到多部作品，需要你选"
        case "unmatched": return "专辑名对上了，资料库查不到这张的发行版或条码"
        default: return "专辑名对上了，副本没有发行版或条码可核对"
        }
    }

    static func confirmation(local: String, candidate: ArtistCandidate) -> String {
        let note = candidate.abbreviation.map { "（\($0)）" } ?? ""
        return "将库内 \(local) 对应到资料库 \(candidate.name)\(note)"
    }

    static let bindingExplanation = "确认后，作品目录按这位艺人的身份读取；本地记录名称不变。"

    static func searchTerm(_ original: String) -> String? {
        let name = original.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...500).contains(name.unicodeScalars.count) ? name : nil
    }

    static func synopsis(_ profile: ArtistProfile) -> String {
        let dates: (String, String)?
        switch profile.type {
        case "Person": dates = ("出生", "逝世")
        case "Group": dates = ("成立", "解散")
        default: dates = nil
        }
        let begin = dates.flatMap { labels in profile.begin.map { "\(labels.0) \($0)" } }
        let end = dates.flatMap { labels in profile.end.map { "\(labels.1) \($0)" } }
        return [artistType(profile.type), profile.area, begin, end].compactMap { $0 }.joined(separator: " · ")
    }

    static func identityNote(local: String, profile: ArtistProfileResponse?) -> String {
        let name = profile?.profile?.name
        let attribution = name.flatMap { !$0.utf8.elementsEqual(local.utf8) ? "收藏里署名为「\(local)」" : nil }
        let method = profile?.bindingMethod.map {
            switch $0 {
            case "manual": "已人工确认"
            case "single": "唯一候选，已自动采用"
            default: "已用本地专辑确认"
            }
        }
        return [attribution, method].compactMap { $0 }.joined(separator: " · ")
    }

    static func source(_ source: ArtistSourceInfo?) -> String {
        let update = source?.fetchedAt.map { "更新于 " + $0.replacingOccurrences(of: "T", with: " ") }
        let cached = source?.cache == "stale" || source?.error != nil
        return (update ?? "资料来源 MusicBrainz") + (cached ? " · 当前显示缓存资料" : "")
    }

    static func workMetadata(_ work: ArtistWork) -> String {
        let names = ["Album": "专辑", "EP": "EP", "Single": "单曲", "Compilation": "精选", "Live": "现场",
                     "Remix": "混音", "Soundtrack": "原声", "Demo": "小样", "Interview": "访谈",
                     "DJ-mix": "连续混音", "Mixtape": "混音带", "Field Recording": "田野录音"]
        let types = ([work.primaryType].compactMap { $0 } + work.secondaryTypes).map { names[$0] ?? $0 }
        return ([work.firstReleaseDate ?? "日期未知"] + types).joined(separator: " · ")
    }

    static func status(_ status: RecordStatus?, circulation: Bool) -> String? {
        switch status {
        case .domestic: circulation ? "国内库存" : "收藏中"
        case .overseas: circulation ? "海外库存" : "收藏中"
        case .transit: "海外在途"
        case .shipping: "售出中"
        case .sold: "已售出"
        case .trash: "回收站"
        case .other(let raw): raw
        case nil: nil
        }
    }

    static func candidateFacts(_ candidate: ArtistCandidate) -> String {
        let facts = [artistType(candidate.type), candidate.area, candidate.abbreviation].compactMap { $0 }
        return facts.isEmpty ? "暂无地区与类型资料" : facts.joined(separator: " · ")
    }

    static func evidence(_ candidate: ArtistCandidate) -> String {
        switch candidate.hasEvidence {
        case true?: "本地专辑有对应作品"
        case false?: "未找到本地专辑对应"
        default: "专辑尚未核对"
        }
    }

    static func homonyms(_ candidates: [ArtistCandidate]) -> [String] {
        var seen: Set<String> = []
        let groups = Dictionary(grouping: candidates) { ArtistCatalog.strictName($0.name) }
        return candidates.compactMap {
            let key = ArtistCatalog.strictName($0.name)
            guard let group = groups[key], group.count > 1, seen.insert(key).inserted else { return nil }
            return "其中 \(group.count) 位以「\($0.name)」同名收录。"
        }
    }

    private static func artistType(_ raw: String?) -> String? {
        let names = ["Person": "个人艺人", "Group": "组合", "Orchestra": "管弦乐团",
                     "Choir": "合唱团", "Character": "角色", "Other": "其他"]
        return raw.map { names[$0] ?? $0 }
    }
}

extension ArtistPresentation {
    static func copyMetadata(_ copy: ArtistCopy, circulation: Bool, showsEdition: Bool) -> String {
        let status = status(copy.record.status, circulation: circulation) ?? ""
        guard showsEdition else { return status }
        let r = copy.record
        let info = r.releaseInfo?.json
        let region = displayCopyRegion(info, legacy: r.pressing)
        let edition = [region.whenFilled, r.obi?.whenFilled].compactMap { $0 }.joined(separator: "·")
        let vinyl = recordMedium(info) == .vinyl ? vinylTag(r.vinyl, info) : ""
        let package = formatPackagingName(r.version ?? "", r.packaging)
        let packaging = package == "待核对" ? "包装待核对" : packagingDisplay(package).name
        return [status, edition, vinyl, packaging].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
