// 核对艺人确认语、标签、控件禁用和日期文案，对照 web/src/components/ArtistResolution.tsx 与 components/ArtistHero/ArtistHero.tsx。
import Foundation
import ObiArtist
import ObiSync
import Testing
@testable import Obi

@Test func artistConfirmationUsesWebCopyAndValidatesSearch() throws {
    let candidate = try ArtistCandidate(data: Data("""
    {"mbid":"candidate","name":"Official Name","disambiguation":"同名组合","type":"Group","hasEvidence":true}
    """.utf8))
    #expect(ArtistPresentation.confirmation(local: "库内艺人", candidate: candidate) ==
            "将库内 库内艺人 对应到资料库 Official Name（同名组合）")
    #expect(ArtistPresentation.bindingExplanation == "确认后，作品目录按这位艺人的身份读取；本地记录名称不变。")
    #expect(ArtistPresentation.candidateFacts(candidate) == "组合 · 同名组合")
    #expect(ArtistPresentation.evidence(candidate) == "本地专辑有对应作品")
    #expect(ArtistPresentation.searchTerm("  別名  ") == "別名")
    #expect(ArtistPresentation.searchTerm("  ") == nil)
    #expect(ArtistPresentation.searchTerm(String(repeating: "字", count: 501)) == nil)
}

@Test func artistPresentationPreservesPartialDatesAndStatusLabels() throws {
    let profile = try ArtistProfile(data: Data("""
    {"name":"Artist","type":"Group","area":"Japan","lifeSpan":{"begin":"1970-03","ended":false}}
    """.utf8))
    #expect(ArtistPresentation.synopsis(profile) == "组合 · Japan · 成立 1970-03")
    let source = try ArtistSourceInfo(data: Data("""
    {"fetchedAt":"2026-12-12T00:10:00","cache":"stale"}
    """.utf8))
    #expect(ArtistPresentation.source(source) == "更新于 2026-12-12 00:10:00 · 当前显示缓存资料")
    #expect(ArtistPresentation.status(.domestic, circulation: false) == "收藏中")
    #expect(ArtistPresentation.status(.overseas, circulation: true) == "海外库存")
    #expect(ArtistPresentation.checkQuestion(title: "Work", count: 1) == "这张是《Work》吗？")
    #expect(ArtistPresentation.checkQuestion(title: "Work", count: 2) == "这几张是《Work》吗？")
}

@Test func artistFiltersKeepTheSelectedEmptyFilterEnabled() {
    let none = ArtistOwnership(works: [], copies: [], verification: nil, complete: true)
    #expect(ArtistPresentation.badge(none.forWork("unknown")) == nil)
    #expect(ArtistPresentation.filterTitle(.owned, ownership: none) == "已收藏 0")
    #expect(!ArtistPresentation.filterEnabled(.pending, selected: .all, ownership: none))
    #expect(ArtistPresentation.filterEnabled(.pending, selected: .pending, ownership: none))
    #expect(ArtistPresentation.filterEnabled(.all, selected: .owned, ownership: none))
}

@Test func artistWriteReloadIncludesDispatchedWritesAsAGroup() {
    let paths = [ArtistWrite.link, .unlink, .bind]
    let waiting = paths.map { PendingOperation(path: $0.path, body: Data(), summary: $0.rawValue) }
    let rejected = PendingOperation(path: ArtistWrite.link.path, body: Data(), summary: "过期",
                                    state: .needsAttention(status: 409, message: "关联已被修改"))
    var rejectedAfterSend = waiting[1]
    rejectedAfterSend.state = .needsAttention(status: 409, message: "关联已被修改")

    #expect(ArtistPresentation.acknowledged(waiting, remaining: waiting).isEmpty)
    #expect(ArtistPresentation.acknowledged(waiting + [rejected], remaining: [rejectedAfterSend]) ==
            [waiting[0], waiting[2]])
    #expect(ArtistPresentation.acknowledged([rejectedAfterSend], remaining: []).isEmpty)
}

@Test func artistGenresShowFirstSixUntilExpanded() {
    let genres = (1...10).map { "风格 \($0)" }
    #expect(ArtistPresentation.visibleGenres(genres, expanded: false) == Array(genres.prefix(6)))
    #expect(ArtistPresentation.visibleGenres(genres, expanded: true) == genres)
    #expect(ArtistPresentation.visibleGenres(["摇滚"], expanded: false) == ["摇滚"])
}
