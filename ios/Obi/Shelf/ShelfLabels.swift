// 对照 release-metadata.ts 和 types.ts 的 labelTags、metaTokens。详情仍保留地区全称。
import ObiCatalog
import ObiCore
import ObiEntry
import SwiftUI

struct ShelfLabels {
    let region, obi, medium, packaging, packagingKind: String
    var tags: [String] {
        [[region, obi].filter { !$0.isEmpty }.joined(separator: "·"), medium, packaging].filter { !$0.isEmpty }
    }

    /// 订单行的版本说明顺序：地区、介质、侧标。
    var orderWords: [String] { [region, medium, obi].filter { !$0.isEmpty } }

    init(_ r: Record) {
        let info = r.releaseInfo
        region = Self.edition(country: info?.countryOverride?.whenFilled ?? info?.country,
                              candidates: info?.regionCandidates, legacy: r.pressing,
                              pending: info?.countryOverride?.whenFilled == nil &&
                                (CopyMetadata(r).isDigitalReference || info?.pendingRelease == "1"))
        obi = r.obi?.whenFilled ?? ""
        let release = r.json["releaseInfo"]
        medium = recordMedium(release) == .vinyl ? vinylTag(r.vinyl, release) : ""
        let raw = formatPackagingName(r.version ?? "", r.packaging)
        packagingKind = packagingDisplay(raw).kind
        packaging = raw == "待核对" ? "包装待核对" : raw.isEmpty ? "" : packagingDisplay(raw).name
    }

    static func edition(country: String?, candidates: String?, legacy: String?, pending: Bool) -> String {
        let names = ["JP":"日", "US":"美", "GB":"英", "DE":"德", "FR":"法", "KR":"韩", "CN":"内地",
                     "HK":"港", "TW":"台", "XE":"欧", "AU":"澳", "XW":"全球"]
        if pending { return "地区待核对" }
        let codes = (country?.whenFilled ?? candidates ?? "").components(separatedBy: "/")
            .map { regionCode($0) }.filter { !$0.isEmpty && $0 != "XU" }
        if codes.count > 3 { return "多地区版" }
        if codes.isEmpty {
            if country?.whenFilled != nil { return "地区待核对" }
            return legacy == "日版" || legacy == "外版" ? legacy ?? "" : ""
        }
        var seen = Set<String>()
        return codes.map { names[$0] ?? regionName($0) }.filter { seen.insert($0).inserted }.joined(separator: "/") + "版"
    }
}

struct ShelfFacts: View {
    let record: Record
    var card = false
    var iconOnly = false
    var order = false

    var body: some View {
        let facts = ShelfLabels(record)
        TagLines(gap: card ? 4 : 6, centered: order) {
            if card {
                ForEach(facts.tags, id: \.self) { tag in
                    Text(tag).obiType(.tag, .semibold).foregroundStyle(ObiInk.blue)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(ObiInk.surface3, in: Capsule())
                        .overlay { Capsule().strokeBorder(ObiInk.strongLine) }
                }
            } else {
                if let label = record.label?.whenFilled {
                    Text(label).obiType(.detail, .semibold).monospacedDigit().foregroundStyle(ObiInk.text)
                        .padding(.horizontal, 5).frame(minHeight: 18)
                        .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(ObiInk.line) }
                }
                if order {
                    // 订单行把版本说明压成一组，用「·」隔开，窄到放不下才整体换行。
                    HStack(spacing: 4) {
                        ForEach(Array(facts.orderWords.enumerated()), id: \.offset) { index, word in
                            if index > 0 { Text("·").foregroundStyle(ObiInk.faint).accessibilityHidden(true) }
                            let isRegion = index == 0 && !facts.region.isEmpty
                            Text(word).fontWeight(isRegion ? .bold : nil)
                                .foregroundStyle(isRegion ? ObiInk.text : ObiInk.muted)
                        }
                        packagingMark(facts)
                    }.lineLimit(1)
                } else {
                    if !facts.region.isEmpty { Text(facts.region).bold().foregroundStyle(ObiInk.text) }
                    if !facts.medium.isEmpty { Text(facts.medium) }
                    if !facts.obi.isEmpty { Text(facts.obi) }
                    packagingMark(facts)
                }
            }
            if LookupOwnership.needsVerification(record) {
                Text("未核对").obiType(.tag, .medium).padding(.horizontal, 4).padding(.vertical, 2)
                    .overlay { RoundedRectangle(cornerRadius: 4).stroke(ObiInk.faint, style: StrokeStyle(dash: [2])) }
            }
        }.webSize(order ? ObiType.detail.rawValue : WebMetric.meta).foregroundStyle(ObiInk.muted)
    }

    @ViewBuilder private func packagingMark(_ facts: ShelfLabels) -> some View {
        if !facts.packaging.isEmpty {
            HStack(spacing: 3) {
                if facts.packaging != "包装待核对" {
                    ObiIcon(.packaging(facts.packagingKind), 13, label: iconOnly ? facts.packaging : nil)
                }
                if !iconOnly || facts.packaging == "包装待核对" { Text(facts.packaging) }
            }
        }
    }
}

struct TagLines: Layout {
    let gap: CGFloat
    /// 同一行高低不一的标签按行居中，订单行用来对齐编号框、文字和虚线框。
    var centered = false
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        measure(proposal.width ?? .infinity, subviews, nil)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = measure(bounds.width, subviews, bounds.origin)
    }
    private func measure(_ width: CGFloat, _ items: Subviews, _ origin: CGPoint?) -> CGSize {
        var rows: [[(item: LayoutSubview, size: CGSize, x: CGFloat)]] = [[]]
        var x: CGFloat = 0, used: CGFloat = 0
        for item in items {
            let size = item.sizeThatFits(.init(width: min(item.sizeThatFits(.unspecified).width, width), height: nil))
            if x > 0 && x + size.width > width + 0.1 { rows.append([]); x = 0 }
            rows[rows.count - 1].append((item, size, x))
            used = max(used, x + size.width)
            x += size.width + gap
        }
        var y: CGFloat = 0
        for (index, row) in rows.enumerated() {
            let height = row.map(\.size.height).max() ?? 0
            if let origin {
                for cell in row {
                    let dy = centered ? (height - cell.size.height) / 2 : 0
                    cell.item.place(at: CGPoint(x: origin.x + cell.x, y: origin.y + y + dy), proposal: .init(cell.size))
                }
            }
            y += height + (index < rows.count - 1 ? 4 : 0)
        }
        return CGSize(width: used, height: y)
    }
}
