// 购买渠道的归并、品牌分组和分店命名，移植 web/src/core/shop-groups.ts。
import Foundation

/// 同店不同写法归并后的一家店。
public struct Shop: Equatable, Sendable {
    /// 出现最多的写法。
    public let name: String
    /// 购买次数。
    public let count: Int

    /// 建立一家店。
    public init(name: String, count: Int) { self.name = name; self.count = count }
}

/// 一个品牌标签，连锁品牌含多家分店。
public struct ShopGroup: Equatable, Identifiable, Sendable {
    /// 稳定标识。
    public let id: String
    /// 标签文字。
    public let label: String
    /// 按次数降序的分店。
    public let shops: [Shop]
    /// 购买总次数。
    public let total: Int
    /// 压缩后的品牌别名。
    public let aliases: [String]
}

/// 小写并去掉空白，判断是否同一家店。
public func normShop(_ name: String) -> String { name.lowercased().filter { !$0.isWhitespace } }

/// 再去掉连字符和各种点，判断是否同一品牌。
func squashShop(_ name: String) -> String {
    name.lowercased().filter { !$0.isWhitespace && !"-_.・·".contains($0) }
}

/// 归并历史店名。extra 是当前值这类不一定出现在历史里的名字，以 0 次计入。
public func mergeShops(_ locations: [String], extra: [String] = []) -> [Shop] {
    var order: [String] = []
    var spellings: [String: [(name: String, count: Int)]] = [:]
    func add(_ name: String, _ count: Int) {
        let key = normShop(name)
        guard !key.isEmpty else { return }
        if spellings[key] == nil { order.append(key); spellings[key] = [] }
        if let index = spellings[key]?.firstIndex(where: { $0.name == name }) { spellings[key]?[index].count += count }
        else { spellings[key]?.append((name, count)) }
    }
    for name in locations { add(name.trimmed, 1) }
    for name in extra where spellings[normShop(name)] == nil { add(name.trimmed, 0) }
    return order.compactMap { key -> Shop? in
        guard let list = spellings[key], var best = list.first else { return nil }
        for item in list where item.count > best.count { best = item }
        return Shop(name: best.name, count: list.reduce(0) { $0 + $1.count })
    }.sorted { $0.count == $1.count ? precedes($0.name, $1.name) : $0.count > $1.count }
}

private func precedes(_ a: String, _ b: String) -> Bool {
    let order = a.compare(b, locale: Locale(identifier: "zh"))
    return order == .orderedSame ? a < b : order == .orderedAscending
}

private let brandLabels = [
    "amazon": "Amazon", "rakuten": "楽天", "yahoo": "Yahoo!", "mercari": "メルカリ", "bookoff": "BOOKOFF", "xianyu": "闲鱼",
    "paypay": "PayPay", "diskunion": "Disk Union", "surugaya": "駿河屋", "meditations": "Meditations", "recofan": "レコファン",
    "tower": "Tower Records", "淘宝": "淘宝", "junkudo": "丸善ジュンク堂",
]

private func prefixLength(_ a: String, _ b: String) -> Int { zip(a, b).prefix { $0 == $1 }.count }

private func longEnough(_ prefix: String) -> Bool {
    prefix.count >= (prefix.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? 4 : 3)
}

/// 已知连锁按别名归组，其余按公共前缀归组。brands 每项是一个品牌的别名，第一个是品牌标识。
public func groupShops(_ shops: [Shop], brands: [[String]]) -> [ShopGroup] {
    let brands = brands.map { $0.map(squashShop) }
    let squashed = shops.map { squashShop($0.name) }
    let known = squashed.map { name in brands.firstIndex { $0.contains(where: name.contains) } }
    var parent = Array(shops.indices)
    func find(_ index: Int) -> Int {
        var root = index
        while parent[root] != root { root = parent[root] }
        return root
    }
    for i in shops.indices {
        for j in shops.indices.dropFirst(i + 1) {
            let together: Bool = if let brand = known[i] { brand == known[j] } else {
                known[j] == nil && longEnough(String(squashed[i].prefix(prefixLength(squashed[i], squashed[j]))))
            }
            if together { parent[find(i)] = find(j) }
        }
    }
    let buckets = Dictionary(grouping: shops.indices, by: find)
    return buckets.values.map { indices in
        let list = indices.map { shops[$0] }
        if list.count < 2 {
            return ShopGroup(id: "one:" + list[0].name, label: list[0].name, shops: list, total: list[0].count, aliases: [])
        }
        let brand = known[indices[0]].map { brands[$0] }
        let label = brand.map { brandLabels[$0[0]] ?? list[0].name } ?? commonLabel(list.map(\.name))
        let own = squashShop(label)
        return ShopGroup(id: brand.map { "brand:" + $0[0] } ?? "pre:" + own, label: label, shops: list,
                         total: list.reduce(0) { $0 + $1.count },
                         aliases: brand.map { $0.contains(own) ? $0 : $0 + [own] } ?? [own])
    }.sorted { $0.total == $1.total ? precedes($0.label, $1.label) : $0.total > $1.total }
}

private func commonLabel(_ names: [String]) -> String {
    let lower = names.map { $0.lowercased() }
    let length = lower.map { prefixLength(lower[0], $0) }.min() ?? 0
    var prefix = names[0].prefix(length)
    while let last = prefix.last, last.isWhitespace || "-_.・·(（".contains(last) { prefix.removeLast() }
    if longEnough(squashShop(String(prefix))) { return String(prefix) }
    return names.min { $0.count < $1.count }?.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? names[0]
}

/// 分店标签去掉品牌前缀。网址型店名保留全名，只有品牌名的显示为「未指定」。
public func branchLabel(_ name: String, aliases: [String]) -> String {
    if name.contains(/\.[A-Za-z]{2,}/) { return name }
    var squashed = "", end: String.Index?
    for index in name.indices {
        squashed += squashShop(String(name[index]))
        if !squashed.isEmpty, aliases.contains(squashed) { end = name.index(after: index) }
    }
    guard let end else { return name }
    let rest = name[end...].drop { $0.isWhitespace || "・·-－:：.".contains($0) }
    if rest.isEmpty { return "未指定" }
    return rest.count < 2 ? name : String(rest)
}

/// 新分店的完整店名「品牌 + 空格 + 分店」。已带品牌的输入不重复加。
public func branchName(_ group: ShopGroup, branch: String) -> String {
    let name = branch.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    if name.isEmpty { return "" }
    let branded = branchLabel(name, aliases: group.aliases) != name || group.aliases.contains(squashShop(name))
    return branded ? name : group.label + " " + name
}

/// 把 lead 放到第一位，其余顺序不变。
public func leadFirst(_ shops: [Shop], lead: String) -> [Shop] {
    guard let index = shops.firstIndex(where: { normShop($0.name) == normShop(lead) }) else { return shops }
    return [shops[index]] + shops[..<index] + shops[(index + 1)...]
}

/// 输入新店名时匹配已有店铺，品牌名命中时列出它的分店。
public func matchShops(_ groups: [ShopGroup], query: String, limit: Int = 4) -> [(group: ShopGroup, shop: Shop)] {
    let text = squashShop(query)
    guard !text.isEmpty else { return [] }
    return Array(groups.flatMap { group in
        group.shops.filter {
            squashShop($0.name).contains(text) || (group.shops.count > 1 && squashShop(group.label).contains(text))
        }.map { (group, $0) }
    }.prefix(limit))
}

/// 标签的估算宽度，只用来平衡两排的长短。
public func shopChipWidth(_ text: String, extra: Double = 0) -> Double {
    text.unicodeScalars.reduce(26 + extra) { $0 + ($1.value >= 0x2E80 ? 13 : 7.5) }
}

/// 分成一起横滑的上下两排，bottom 为真的固定在下排。不超过 single 项时只排下排。
public func splitShopLines<Item>(_ items: [Item], single: Int = 3, width: (Item) -> Double,
                                 bottom: (Item) -> Bool = { _ in false }) -> (top: [Item], bottom: [Item]) {
    if items.count <= single { return ([], items) }
    var top: [Item] = [], low = items.filter(bottom)
    var topWidth = 0.0, lowWidth = low.reduce(0) { $0 + width($1) }
    for item in items where !bottom(item) {
        if topWidth <= lowWidth { top.append(item); topWidth += width(item) }
        else { low.append(item); lowWidth += width(item) }
    }
    return (top, low)
}
