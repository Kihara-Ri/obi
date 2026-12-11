// 账本命中和待核对排序，对照 web/src/core/lookup.ts、pages/PendingReleases.tsx 与 pages/AlbumResults.tsx。
import Foundation
import ObiCore
import ObiEntry

public enum LookupOwnership {
    public static func matching(_ records: [Record], query: LookupQuery) -> [Record] {
        switch query {
        case .barcode(let barcode):
            records.filter { lookupBarcodeDigits($0.releaseInfo?.barcode ?? "") == barcode && $0.releaseInfo != nil }
        case .catalog(let catalog):
            records.filter { catalogNumbers($0.releaseInfo?.catalogNumber).contains(catalogNumberKey(catalog)) }
        case .text: []
        }
    }

    public static func albums(_ records: [Record], title: String, artist: String) -> [Record] {
        let title = plain(title), artist = plain(artist)
        guard !title.isEmpty else { return [] }
        return records.filter {
            let credited = plain($0.artist ?? "")
            return plain($0.title ?? "") == title
                && (artist.isEmpty || credited.isEmpty || credited.contains(artist) || artist.contains(credited))
        }
    }

    public static func needsVerification(_ record: Record) -> Bool {
        guard record.status != .sold, record.status != .trash else { return false }
        let info = record.releaseInfo
        return info?.pendingRelease == "1" || (identityOf(info?.json).isEmpty || isDigitalReference(info?.json))
            && info?.manualRelease != "1"
    }

    public static func pending(_ records: [Record]) -> [Record] {
        let order: [RecordStatus] = [.domestic, .overseas, .transit, .shipping]
        return records.filter(needsVerification).sorted { lhs, rhs in
            let a = lhs.status.flatMap { order.firstIndex(of: $0) } ?? order.count
            let b = rhs.status.flatMap { order.firstIndex(of: $0) } ?? order.count
            return a < b
        }
    }

    public static func catalogNumbers(_ raw: String?) -> Set<String> {
        Set((raw ?? "").components(separatedBy: " / ").map(catalogNumberKey).filter { !$0.isEmpty })
    }

    public static func isOwned(_ candidate: ReleaseCandidate, numbers: Set<String>) -> Bool {
        !numbers.isDisjoint(with: catalogNumbers(ReleaseInfo(candidate.releaseInfo).catalogNumber))
    }

    public static func status(_ status: RecordStatus?, circulation: Bool) -> String {
        switch status {
        case .domestic: circulation ? "国内库存" : "收藏中"
        case .overseas: circulation ? "海外库存" : "收藏中"
        case .transit: "海外在途"
        case .shipping: "售出中"
        case .sold: "已售出"
        case .trash: "回收站"
        case .other(let value): value
        case nil: ""
        }
    }

    public static func note(_ records: [Record], circulation: Bool) -> String {
        guard !records.isEmpty else { return "还没有" }
        let states = records.map { status($0.status, circulation: circulation) }.joined(separator: "、")
        return "已有 \(records.count) 张（\(states)）"
    }

    private static func plain(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: #"[^\p{L}\p{N}]"#, with: "", options: .regularExpression)
    }
}
