// 委托清单按状态分段与「已找到」那行的一句话，对照 web/src/core/reserve-sections.ts。段内保持原顺序。
import ObiCore

public struct ReserveSections: Equatable, Sendable {
    public let wanted: [ReserveItem]
    public let found: [ReserveItem]
    public let delivered: [ReserveItem]
    public let foundNote: String

    public init(_ items: [ReserveItem], records: [Record]) {
        wanted = items.filter { $0.status == .wanted }
        found = items.filter { $0.status == .found }
        delivered = items.filter { $0.status == .delivered }
        // 能交付：已找到且副本在库，在途的要等到货
        let stocked = Set(records.filter { [.domestic, .overseas].contains($0.status) }.compactMap(\.id))
        let ready = found.count { $0.recordID.map(stocked.contains) == true }
        let unlinked = found.count { $0.recordID == nil }
        foundNote = [ready > 0 ? "其中 \(ready) 张可交付" : "", unlinked > 0 ? "\(unlinked) 张待入库" : ""]
            .filter { !$0.isEmpty }.joined(separator: "　")
    }
}
