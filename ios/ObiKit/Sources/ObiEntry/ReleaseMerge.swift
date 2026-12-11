// 移植 web/src/core/release-merge.ts 与 release-group.ts 的重复候选及同版分组。
import Foundation
import ObiCore

func normalizedCatalog(_ value: String) -> String {
    value.nfkc.replacingRegex("[^A-Za-z0-9_]", with: "").lowercased()
}

private func barcodeDigits(_ value: String) -> String { value.replacingRegex("[^0-9]", with: "") }

private func facts(_ candidate: ReleaseCandidate) -> [String: String] {
    let info = candidate.releaseInfo
    func loose(_ text: String) -> String { text.trimmed.lowercased().replacingRegex(#"\s+"#, with: " ") }
    return [
        "barcode": barcodeDigits(info.text("barcode")), "catno": normalizedCatalog(info.text("catalogNumber")),
        "label": loose(info.text("label")), "medium": reportedMedium(info)?.rawValue ?? "",
        "title": loose(candidate.title), "country": regionCode(info.text("country")), "date": info.text("releaseDate").trimmed,
        "packaging": loose(info.text("packaging")), "edition": loose(info.text("edition")),
        "discs": (info["discCount"]?.stringValue ?? info["discCount"]?.intValue.map(String.init) ?? "").trimmed,
    ]
}

private func dateFits(_ a: String, _ b: String) -> Bool {
    a.isEmpty || b.isEmpty || a.hasPrefix(b) || b.hasPrefix(a)
}

private func compatible(_ a: [String: String], _ b: [String: String]) -> Bool {
    guard ["barcode", "catno"].contains(where: { a[$0] != "" && a[$0] == b[$0] }) else { return false }
    return a.allSatisfy { key, value in
        let other = b[key] ?? ""
        return key == "date" ? dateFits(value, other) : value.isEmpty || other.isEmpty || value == other
    }
}

private func mergeable(_ c: ReleaseCandidate) -> Bool {
    !isDigitalReference(c.releaseInfo) && !c.id.hasPrefix("itunes-") && !c.id.hasPrefix("deezer-")
}

private struct CandidateFacts {
    let index: Int
    let candidate: ReleaseCandidate
    let facts: [String: String]

    var richness: Int {
        facts.values.reduce(0) { $0 + ($1.isEmpty ? 0 : 100 + $1.utf16.count) }
            + (mediaFormats(candidate.releaseInfo).isEmpty ? 0 : 100)
    }
}

private struct ReleaseCluster {
    var members: [CandidateFacts]
    var facts: [String: String]

    mutating func add(_ entry: CandidateFacts) {
        members.append(entry)
        for (key, value) in entry.facts {
            let old = facts[key] ?? ""
            if key == "date" ? value.utf16.count > old.utf16.count : old.isEmpty && !value.isEmpty {
                facts[key] = value
            }
        }
    }

    var placed: (index: Int, candidate: ReleaseCandidate) {
        let head = members[0].candidate
        let index = members.map(\.index).min() ?? members[0].index
        let rest = members.dropFirst().map(\.candidate)
        guard !rest.isEmpty else { return (index, head) }
        var alsoIn = head.alsoIn
        var seen = Set([head.id] + alsoIn.map { $0.text("id") })
        var info = head.releaseInfo
        for candidate in rest {
            let reference = textFields(["id": candidate.id, "source": sourceOf(candidate.id).rawValue, "url": candidate.url])
            for item in [reference] + candidate.alsoIn where seen.insert(item.text("id")).inserted {
                alsoIn.append(item)
            }
            for member in candidate.releaseInfo.objectMembers ?? [] {
                let prior = info[member.key]
                if member.key == "releaseDate" {
                    let earlier = prior?.stringValue ?? ""
                    if let date = member.value.stringValue, date.utf16.count > earlier.utf16.count, dateFits(date, earlier) {
                        info = info.with(member.key, member.value)
                    }
                } else if (prior?.truthy != true || prior?.arrayValues?.isEmpty == true), member.value.truthy {
                    info = info.with(member.key, member.value)
                }
            }
        }
        var json = head.json.with("releaseInfo", info).with("alsoIn", .array(alsoIn))
            .with("folded", .number(String(rest.count)))
        for key in ["cover", "coverSmall"] where head.json.text(key).isEmpty {
            if let other = rest.first(where: { !$0.json.text(key).isEmpty }) { json = json.withText(key, other.json.text(key)) }
        }
        return (index, ReleaseCandidate(json))
    }
}

/// 合并同一实物版本的重复条目。可归入多个不同组的候选单独保留。
public func collapseSame(_ candidates: [ReleaseCandidate]) -> [ReleaseCandidate] {
    let entries = candidates.enumerated().map { CandidateFacts(index: $0, candidate: $1, facts: facts($1)) }
    let sorted = entries.sorted { a, b in a.richness == b.richness ? a.index < b.index : a.richness > b.richness }
    var clusters: [ReleaseCluster] = []
    var loose: [(index: Int, candidate: ReleaseCandidate)] = []
    for entry in sorted {
        guard mergeable(entry.candidate) else { loose.append((entry.index, entry.candidate)); continue }
        let matches = clusters.indices.filter { compatible(clusters[$0].facts, entry.facts) }
        if matches.count == 1 { clusters[matches[0]].add(entry) }
        else { clusters.append(.init(members: [entry], facts: entry.facts)) }
    }
    return (clusters.map(\.placed) + loose).sorted { $0.index < $1.index }.map(\.candidate)
}

private func sameKey(_ candidate: ReleaseCandidate) -> String? {
    guard mergeable(candidate) else { return nil }
    let info = candidate.releaseInfo
    let code = barcodeDigits(info.text("barcode")), catalog = normalizedCatalog(info.text("catalogNumber"))
    guard !code.isEmpty || !catalog.isEmpty else { return nil }
    return [code, catalog, info.text("label").trimmed.lowercased(), reportedMedium(info)?.rawValue ?? "",
            candidate.title.trimmed.lowercased()].joined(separator: "|")
}

/// 最大一组只差地区或日期的候选，平手保留先出现的组。
public func indistinctGroup(_ candidates: [ReleaseCandidate]) -> [ReleaseCandidate] {
    var keys: [String] = []
    var grouped: [String: [ReleaseCandidate]] = [:]
    for candidate in candidates {
        guard let key = sameKey(candidate) else { continue }
        if grouped[key] == nil { keys.append(key) }
        grouped[key, default: []].append(candidate)
    }
    var best: [ReleaseCandidate] = []
    for key in keys {
        guard let list = grouped[key], list.count >= 2, list.count > best.count else { continue }
        let pairs = Set(list.map { $0.releaseInfo.text("country") + "|" + $0.releaseInfo.text("releaseDate") })
        if pairs.count > 1 { best = list }
    }
    return best
}

/// 所有已知日期的共同精度，有未知时保留空值。
public func commonDate(_ dates: [String]) -> String {
    let known = dates.map(\.trimmed).sorted()
    guard let first = known.first, !first.isEmpty else { return "" }
    if known.allSatisfy({ $0 == first }) { return first }
    let month = String(first.prefix(7))
    if month.matches(#"^[0-9]{4}-[0-9]{2}$"#), known.allSatisfy({ $0.hasPrefix(month) }) { return month }
    let year = String(first.prefix(4))
    return year.matches(#"^[0-9]{4}$"#) && known.allSatisfy { $0.hasPrefix(year) } ? year : ""
}

private func codesOf(_ group: [ReleaseCandidate]) -> [String] {
    var seen: Set<String> = []
    return group.map { regionCode($0.releaseInfo.text("country")) }.filter { !$0.isEmpty && seen.insert($0).inserted }
}

/// 保留代表条目的资料及整组共同发行日期，记录备选地区和发行版。
public func mergeGroup(_ info: JSONValue, _ representative: ReleaseCandidate, _ group: [ReleaseCandidate]) -> JSONValue {
    info.overlay(textFields([
        "country": "", "releaseDate": commonDate(group.map { $0.releaseInfo.text("releaseDate") }),
        "regionCandidates": codesOf(group).joined(separator: " / "),
        "alternateReleaseIds": group.filter { $0.id != representative.id }.map(\.id).joined(separator: " / "),
    ]))
}

/// 整组一致时采用日版或外版分类。
public func groupPressing(_ group: [ReleaseCandidate]) -> String {
    if group.contains(where: { $0.releaseInfo.text("country").trimmed.isEmpty }) { return "" }
    let regions = Set(codesOf(group).map { releaseRegion($0) })
    return regions.count == 1 ? regions.first ?? "" : ""
}

/// 详情里的未细分地区显示。
public func undeterminedRegion(_ info: JSONValue?) -> String {
    let codes = (info?.text("regionCandidates") ?? "").components(separatedBy: "/").map(\.trimmed).filter { !$0.isEmpty }
    return codes.isEmpty ? "" : "未细分（\(codes.map(regionName).joined(separator: " / "))）"
}
