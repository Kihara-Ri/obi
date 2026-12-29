// 覆盖 web/tests/release-flow、release-merge 与 release-group 的状态机和候选组合用例。
import ObiCore
@testable import ObiEntry
import Testing

private func play(_ events: FlowEvent..., from flow: Flow = FLOW_START) -> Flow { events.reduce(flow, flowStep) }

@Test func flowCountsOnlyActualMissesAndReportsExactStatus() {
    let start = FlowEvent.start(kind: .barcode, query: "4988")
    let miss = FlowEvent.result(kind: .barcode, outcome: .none(note: ""))
    #expect(!manualOffered(FLOW_START, offline: false))
    #expect(manualOffered(FLOW_START, offline: true))
    #expect(flowStatus(FLOW_START, offline: true) == "当前没有网络，可以先按待核对录入")
    let first = play(start, miss)
    #expect(first.attempts == 1)
    #expect(!manualOffered(first, offline: false))
    #expect(flowStatus(first, offline: false) == "条码查不到，试试唱片编号（侧标或背面的编号，如 SRCL-1234）")
    let twice = play(start, miss, from: first)
    #expect(twice.attempts == 2)
    #expect(manualOffered(twice, offline: false))
    #expect(flowStatus(twice, offline: false) == "条码还是查不到，可以手动录入")
    let catalog = play(.start(kind: .catalog, query: "SRCL-1"), .result(kind: .catalog, outcome: .none(note: "")), from: first)
    #expect(flowStatus(catalog, offline: false) == "这个编号也查不到，可以手动录入")
    #expect(flowStep(catalog, .reset).attempts == 2)
    let invalid = play(.result(kind: .barcode, outcome: .invalid(message: "条码校验位不对")))
    #expect(invalid.attempts == 0)
    #expect(flowStatus(invalid, offline: false) == "条码校验位不对")
    let retry = play(start, .retry(kind: .barcode, retry: 1))
    #expect(flowStatus(retry, offline: false) == "资料库没有答复，第 2 次重试…")
    #expect(flowStatus(play(.retry(kind: .barcode, retry: 2)), offline: false) == "资料库没有答复，第 3 次重试…")
    let down = play(.result(kind: .barcode, outcome: .unavailable(note: "")), from: retry)
    #expect(down.attempts == 1)
    #expect(flowStatus(down, offline: false) == "资料库暂时不可用")
    #expect(RETRY_DELAYS == [1500, 3000])
    #expect(MANUAL_AFTER == 2)
}

@Test func sourceFailuresAndPhasePriority() throws {
    let mb = makeCandidate("musicbrainz:1", "", "")
    #expect(outcomeOf([mb, mb], sources: textFields(["musicbrainz":"found","discogs":"none"]))
            == .found(count: 2, note: "", lead: "找到"))
    #expect(outcomeOf([mb], sources: textFields(["local": "found"])) == .found(count: 1, note: "", lead: "本地已确认"))
    #expect(outcomeOf([], sources: textFields(["musicbrainz": "none", "discogs": "Discogs 暂时不可用"]))
            == .unavailable(note: "Discogs 暂时不可用"))
    #expect(outcomeOf([], sources: textFields(["musicbrainz": "none"])) == .none(note: ""))
    let digital = makeCandidate("itunes-1", "", "")
    #expect(flowStatus(play(.result(kind: .barcode, outcome: outcomeOf([digital]))), offline: false) == "仅找到 1 条数字参考")
    let src = try rawJSON(#"{"discogs":"Discogs 暂时不可用","musicbrainz":"20 秒内没有答复，已跳过","itunes":"none"}"#)
    #expect(failedSources(src) == "Discogs 暂时不可用；MusicBrainz：20 秒内没有答复，已跳过")
    #expect(flowPhase(play(.start(kind: .barcode, query: "1")), entryFlags(.pending)) == .searching)
    #expect(flowPhase(FLOW_START, entryFlags(.pending)) == .entry)
    #expect(flowPhase(FLOW_START, identityFromId("x")) == .bound)
    #expect(flowPhase(FLOW_START, .emptyObject) == .idle)
    for kind in EntryKind.allCases { #expect(entryKindOf(entryFlags(kind)) == kind) }
    #expect(entryKindOf(textFields(["itunesId": "1", "catalogKind": "digital"])) == .pending)
    #expect(entryKindOf(textFields(["musicBrainzReleaseId": "x", "format": "CD"])) == nil)
}

func makeCandidate(_ id: String, _ country: String, _ date: String, _ extra: [String: String] = [:]) -> ReleaseCandidate {
    let info = textFields(["barcode": "0074646420027", "catalogNumber": "CK 64200", "label": "Columbia",
                           "format": "CD", "country": country, "releaseDate": date]).overlay(textFields(extra))
    return ReleaseCandidate(textFields(["id": id, "title": "示例专辑", "artist": "示例艺人"]).with("releaseInfo", info))
}

@Test func collapseOnlyJoinsUnambiguousCompatibleDuplicates() throws {
    let list = collapseSame([makeCandidate("a", "US", "1994-04"),
                             makeCandidate("b", "US", "1994-04-05", ["packaging": "Jewel Case"]),
                             makeCandidate("c", "CA", "1994-04")])
    #expect(list.map(\.id) == ["b", "c"])
    let first = try #require(list.first)
    #expect(first.folded == 1)
    #expect(first.releaseInfo.text("releaseDate") == "1994-04-05")
    #expect(first.alsoIn.map { $0.text("id") } == ["a"])
    let filled = try #require(collapseSame([makeCandidate("a", "US", "1994", ["catalogNumber": ""]),
                                           makeCandidate("b", "US", "", ["packaging": "Jewel Case"])]).first)
    #expect(filled.releaseInfo.text("releaseDate") == "1994")
    #expect(filled.releaseInfo.text("catalogNumber") == "CK 64200")
    #expect(filled.releaseInfo.text("packaging") == "Jewel Case")
    #expect(collapseSame([makeCandidate("a", "US", "1994"), makeCandidate("b", "US", "1994", ["label": "Sony"])]).count == 2)
    #expect(collapseSame([makeCandidate("a", "US", "1994-04"), makeCandidate("b", "US", "1994-05")]).count == 2)
    let ambiguous = [makeCandidate("us", "US", "1994"), makeCandidate("ca", "CA", "1994"), makeCandidate("x", "", "1994")]
    #expect(collapseSame(ambiguous).map(\.id) == ["us", "ca", "x"])
    let merged = collapseSame([makeCandidate("a", "US", "1994-04"), makeCandidate("b", "US", "1994-04-05"),
                               makeCandidate("c", "CA", "1994-04"), makeCandidate("d", "GB", "1994-03-28"),
                               makeCandidate("e", "JP", "1994-04-20", ["catalogNumber":"SRCS 7300", "barcode":"4988009730025"])])
    let outcome = outcomeOf(merged, sources: textFields(["musicbrainz": "found", "discogs": "Discogs 暂时不可用"]))
    #expect(outcome == .found(count: 2, note: "Discogs", lead: "找到"))
    #expect(flowStatus(play(.result(kind: .barcode, outcome: outcome)), offline: false) == "找到 2 个版本，请选择 · Discogs 没连上")
}

@Test func groupsKeepRegionAlternativesAndSharedDate() throws {
    let list = [makeCandidate("a", "AU", "2013-05-10"), makeCandidate("b", "GB", "2013-05-06"),
                makeCandidate("c", "US", "2013-05-14")]
    #expect(indistinctGroup(list).map(\.id) == ["a", "b", "c"])
    let mixed = Array(list.prefix(2)) + [makeCandidate("d", "JP", "2013-05-08", ["label": "Hostess"]),
                                        makeCandidate("e", "DE", "2013", ["format": "12\" Vinyl"])]
    #expect(indistinctGroup(mixed).map(\.id) == ["a", "b"])
    #expect(indistinctGroup([makeCandidate("a", "GB", "2013"), makeCandidate("b", "GB", "2013")]).isEmpty)
    #expect(indistinctGroup(Array(list.prefix(1))).isEmpty)
    let blank = ["barcode": "", "catalogNumber": ""]
    #expect(indistinctGroup([makeCandidate("a", "AU", "", blank), makeCandidate("b", "GB", "", blank)]).isEmpty)
    let tracklist = JSONValue.array([.string("示例曲目")])
    let info = mergeGroup(list[0].releaseInfo.with("tracklist", tracklist), list[0], list)
    #expect(info.text("country").isEmpty && info.text("releaseDate") == "2013-05")
    #expect(info.text("regionCandidates") == "AU / GB / US" && info.text("alternateReleaseIds") == "b / c")
    #expect(info["tracklist"] == tracklist)
    #expect(undeterminedRegion(info) == "未细分（澳大利亚 / 英国 / 美国）")
    #expect(undeterminedRegion(textFields(["country": "GB"])).isEmpty)
    #expect(groupPressing(Array(list.prefix(2))) == "外版")
    #expect(groupPressing([makeCandidate("a", "JP", "1"), makeCandidate("b", "JP", "2")]) == "日版")
    #expect(groupPressing([makeCandidate("a", "JP", ""), makeCandidate("b", "GB", "")]).isEmpty)
    #expect(groupPressing([makeCandidate("a", "", ""), makeCandidate("b", "GB", "")]).isEmpty)
    #expect(displayRegion("", legacy: "外版", candidates: "AU / GB / US") == "澳大利亚 / 英国 / 美国")
    #expect(displayRegion("", candidates: "SE / JP") == "瑞典 / 日本")
    #expect(displayRegion("", candidates: "AU / GB / US / DE") == "多地区")
    #expect(displayRegion("GB", candidates: "AU / GB") == "英国")
    #expect(displayRegion("", legacy: "外版", candidates: "") == "地区待核对")
    #expect(displayRegion("", candidates: "UK / GB / US / US") == "英国 / 美国")
}

@Test(arguments: [
    (["2013-05-10", "2013-05-06", "2013-05-14"], "2013-05"),
    (["2013-05-10", "2013-06-01"], "2013"), (["2014-01-01", "2013-12-30"], ""),
    (["2013-05-10", ""], ""), (["2013-05-10", "2013-05-10"], "2013-05-10"), (["", ""], ""),
])
func sharedDatePrecision(_ dates: [String], _ expected: String) { #expect(commonDate(dates) == expected) }
