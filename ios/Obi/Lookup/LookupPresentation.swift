// 查询结果的文案、排序和操作条件，对照 web/src/pages/{LookupPage,LookupText,LookupCard,AlbumResults,PendingReleases}.tsx。
import Foundation
import ObiCatalog
import ObiCore
import ObiEntry

enum LookupPresentation {
    static let prompt = "条码、编号或专辑名"
    static let initialVersionCount = 5
    static let initialArtistCount = 5

    static func exactTitle(_ candidates: [ReleaseCandidate]) -> String {
        guard let first = candidates.first else { return "资料库没有精确匹配" }
        let confirmed = ReleaseInfo(first.releaseInfo).barcodeConfirmedByUser == "1"
        return "\(confirmed ? "本地已确认" : "资料库找到") \(candidates.count) 个版本"
    }

    static func albumTitle(count: Int, hasArtists: Bool) -> String {
        if count > 0 { return "找到 \(count) 张专辑，点开看版本" }
        return hasArtists ? "没有名字相近的专辑，可以从艺人进去找" : "没有找到相近的专辑"
    }

    static func targetTitle(_ title: String?) -> String {
        "正在为「\(displayReleaseTitle(title ?? ""))」确认发行版"
    }

    static func moreVersions(_ count: Int) -> String { "还有 \(count) 个版本" }

    static func copyConfirmation(question: Bool) -> String { question ? "已复制，连同提问" : "资料已复制" }

    static func candidateAction(_ candidate: ReleaseCandidate, confirming: Bool, busy: Bool) -> String {
        if busy { return "读取中…" }
        if isDigitalReference(identityFromCandidate(candidate)) { return "使用作品资料" }
        return confirming ? "确认为这张的版本" : "以此入库"
    }

    static func actionAllowed(busy: Bool, locked: Bool, asksMedium: Bool, chosen: Medium?) -> Bool {
        !busy && !locked && (!asksMedium || chosen != nil)
    }

    static func rankAlbums(_ albums: [CatalogAlbum], records: [Record]) -> [LookupAlbumMatch] {
        albums.map { .init(album: $0, copies: LookupOwnership.albums(records, title: $0.title, artist: $0.artist)) }
            .sorted { !$0.copies.isEmpty && $1.copies.isEmpty }
    }

    static func rankVersions(_ versions: [ReleaseCandidate], owned: [Record]) -> [LookupVersionMatch] {
        let numbers = owned.reduce(into: Set<String>()) { $0.formUnion(LookupOwnership.catalogNumbers($1.releaseInfo?.catalogNumber)) }
        return versions.map { .init(release: $0, owned: LookupOwnership.isOwned($0, numbers: numbers)) }
            .sorted { $0.owned && !$1.owned }
    }
}

struct LookupAlbumMatch: Identifiable, Equatable {
    let album: CatalogAlbum
    let copies: [Record]
    var id: String { album.id }
}

struct LookupVersionMatch: Identifiable, Equatable {
    let release: ReleaseCandidate
    let owned: Bool
    var id: String { release.id }
}
