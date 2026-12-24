// 购买渠道的归并与品牌分组，用例对照 web/tests/shop-groups.test.mjs。
import Testing
@testable import ObiEntry

private let brands = [["amazon", "亚马"], ["bookoff", "ブックオフ"], ["diskunion", "disk union", "ディスクユニオン"], ["tower", "タワレコ"]]
private func groups(_ names: [String], extra: [String] = []) -> [ShopGroup] {
    groupShops(mergeShops(names, extra: extra), brands: brands)
}

@Test func shopSpellingsOfOneChainShareABrand() throws {
    let all = groups(["BOOKOFF 秋葉原駅前店", "Book Off 松本店", "ブックオフ 新宿", "BOOKOFF 秋葉原駅前店", "Amazon"])
    let chain = try #require(all.first { $0.shops.count > 1 })
    #expect(chain.label == "BOOKOFF" && chain.shops.count == 3)
    #expect(all.first { $0.label == "Amazon" }?.shops.count == 1)
    #expect(groups(["Disk union下北沢店", "diskunion 新宿", "Disk Union 渋谷店"]).map(\.label) == ["Disk Union"])
}

@Test func shopBranchLabelsDropTheBrand() throws {
    let chain = try #require(groups(["BOOKOFF 秋葉原駅前店", "Book Off 松本店"]).first)
    #expect(Set(chain.shops.map { branchLabel($0.name, aliases: chain.aliases) }) == ["松本店", "秋葉原駅前店"])
    #expect(branchLabel("某某商店", aliases: chain.aliases) == "某某商店")
    #expect(branchName(chain, branch: " 吉祥寺店 ") == "BOOKOFF 吉祥寺店")
    #expect(branchName(chain, branch: "ブックオフ 新宿店") == "ブックオフ 新宿店")
    #expect(branchName(chain, branch: "  ") == "")
}

@Test func unknownShopsGroupByLongEnoughPrefix() throws {
    let all = groups(["示例唱片行", "示例唱片行 C 店", "示例代购", "abc 店", "abd 店"])
    let chains = all.filter { $0.shops.count > 1 }
    #expect(chains.map(\.label) == ["示例唱片行"] && chains.first?.shops.count == 2)
    #expect(all.contains { $0.label == "示例代购" && $0.shops.count == 1 })
    #expect(mergeShops(["Disk union", "disk union", "DISK UNION", "tower.jp"]).first?.count == 3)
}

@Test func onlineShopsKeepTheirFullName() throws {
    let tower = try #require(groups(["tower.jp", "タワレコ渋谷店", "Tower Records 新宿", "Tower Records"]).first)
    let labels = tower.shops.map { branchLabel($0.name, aliases: tower.aliases) }
    #expect(tower.label == "Tower Records")
    #expect(Set(labels) == ["tower.jp", "渋谷店", "新宿", "未指定"])
}

@Test func currentShopJoinsItsBrandAndLeads() throws {
    let all = groups(["BOOKOFF 秋葉原駅前店", "BOOKOFF 松本店"], extra: ["", "BOOKOFF　武蔵小金井店"])
    #expect(all.count == 1 && all[0].shops.contains(Shop(name: "BOOKOFF　武蔵小金井店", count: 0)))
    let shops = [Shop(name: "A", count: 5), Shop(name: "B", count: 3), Shop(name: "C", count: 1)]
    #expect(leadFirst(shops, lead: "C").map(\.name) == ["C", "A", "B"])
    #expect(leadFirst(shops, lead: "不存在") == shops)
}

@Test func typingMatchesKnownShops() {
    let all = groups(["BOOKOFF 秋葉原駅前店", "Book Off 武蔵小金井店", "Amazon"])
    #expect(matchShops(all, query: "小金井").map(\.shop.name) == ["Book Off 武蔵小金井店"])
    #expect(matchShops(all, query: "book off").count == 2)
    #expect(matchShops(all, query: "").isEmpty)
}

@Test func shopLinesKeepChainsBelowAndBalance() {
    let items: [(String, Bool, Double)] = [("A", true, 100), ("b", false, 60), ("c", false, 60), ("D", true, 100), ("e", false, 60), ("f", false, 60)]
    let lines = splitShopLines(items, width: \.2, bottom: \.1)
    #expect(lines.bottom.prefix(2).map(\.0) == ["A", "D"])
    #expect(lines.top.allSatisfy { !$0.1 } && lines.top.count + lines.bottom.count == 6)
    #expect(abs(lines.top.reduce(0) { $0 + $1.2 } - lines.bottom.reduce(0) { $0 + $1.2 }) <= 100)
    #expect(splitShopLines(Array(items.prefix(3)), width: \.2).top.isEmpty)
}
