// 验证 web/src/core/tracklist.ts 对分碟 JSON 和旧曲目原文的解析规则。
import Foundation
import ObiCore
import Testing

@Test func structuredTracksUseVinylSideAndRoundedDuration() throws {
    let json = try JSONValue(data: Data(#"""
        {"tracklist":["旧资料"],"media":[{"position":2,"format":"12\" Vinyl","title":"唱片标题",
        "tracks":[{"position":1,"number":"C1","title":"  一首歌 ","lengthMs":60500},
                  {"position":2,"title":"第二首","lengthMs":0},{"position":3,"title":" "}]}]}
        """#.utf8))
    let disc = try #require(ReleaseInfo(json).trackDiscs.first)
    #expect(disc.label(reference: false) == "12\" Vinyl 2")
    #expect(disc.label(reference: true) == "第 2 组")
    #expect(disc.tracks.count == 2)
    #expect(disc.tracks[0].title == "一首歌")
    #expect(disc.tracks[0].displayNumber == "C1")
    #expect(disc.tracks[0].duration == "1:01")
    #expect(disc.tracks[1].displayNumber == "02")
    #expect(disc.tracks[1].duration == nil)
}

@Test func legacyTracksKeepNamesAndGroupByFirstAppearance() throws {
    let json = try JSONValue(data: Data(#"{"tracklist":["Intro","2-07 Twenty-One","Next","1-08 Finale"," "]}"#.utf8))
    let discs = ReleaseInfo(json).trackDiscs
    #expect(discs.map(\.position) == [1, 2])
    #expect(discs[0].tracks.map(\.displayNumber) == ["01", "08"])
    #expect(discs[1].tracks.map(\.title) == ["Twenty-One", "Next"])
}
