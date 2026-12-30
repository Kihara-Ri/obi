// 同款批次的实物仍各有 ID；汇总行、数量选择、共享照片和包裹展示只复用相同版次。
import Foundation
import ObiCore

public struct StockLotGroup: Identifiable, Equatable, Sendable {
    public let records: [Record]
    public var representative: Record {
        records.reduce(records[0]) { ($1.photoCount ?? 0) > ($0.photoCount ?? 0) ? $1 : $0 }
    }
    public var id: String { records[0].id ?? "" }
    public var ids: [String] { records.compactMap(\.id) }
}

public enum StockLots {
    public enum Scope { case inventory, shipment, photos }

    // 同一库存/运输组须符合采购和状态字段；照片仅依据明确确认的批次和版次。
    public static func groups(_ records: [Record], scope: Scope,
                              reserved: (String) -> Bool = { _ in false }) -> [StockLotGroup] {
        let edition = ["stockLot", "title", "artist", "version", "pressing", "releaseInfo", "vinyl", "packaging"]
        let fields = scope == .photos ? edition : edition + ["status", "price", "currency", "location", "date", "storage", "askPrice"]
        var buckets: [Data: [Record]] = [:]
        for r in records {
            guard let id = r.id, let lot = r.json["stockLot"]?.stringValue, !lot.isEmpty else { continue }
            if scope == .inventory {
                guard r.status == .domestic || r.status == .overseas,
                      r.listed != true, r.shipmentId == nil, r.label == nil, !reserved(id) else { continue }
            }
            guard let key = try? JSONValue.array(fields.map { r.json[$0] ?? .null }).encoded() else { continue }
            buckets[key, default: []].append(r)
        }
        var grouped: [String: StockLotGroup] = [:], hidden = Set<String>()
        for bucket in buckets.values {
            let known = Set(bucket.compactMap(\.obi).filter { !$0.isEmpty })
            // 未知兼容唯一已确认状态；若出现冲突，不把未知成员分配给任一已知版次。
            for members in Dictionary(grouping: bucket, by: { known.count <= 1 ? "" : $0.obi ?? "" }).values {
                guard let first = members.first?.id else { continue }
                grouped[first] = StockLotGroup(records: members)
                hidden.formUnion(members.dropFirst().compactMap(\.id))
            }
        }
        return records.filter { r in r.id.map { !hidden.contains($0) } ?? true }
            .map { r in r.id.flatMap { grouped[$0] } ?? StockLotGroup(records: [r]) }
    }

    public static func group(_ records: [Record], selecting: Bool, reserved: (String) -> Bool)
        -> (visible: [Record], counts: [String: Int], members: [String: [String]]) {
        let groups = groups(records, scope: .inventory, reserved: reserved)
        var counts: [String: Int] = [:], members: [String: [String]] = [:]
        for group in groups where group.records.count > 1 {
            if let id = group.representative.id {
                counts[id] = group.records.count
                members[id] = group.ids
            }
        }
        return (groups.map(\.representative), counts, members)
    }

    /// 自己有原图时优先展示自己的；没有时才展示同款组中实际存在的照片，不伪造物理副本文件。
    public static func photoSource(for record: Record, among records: [Record]) -> Record {
        guard (record.photoCount ?? 0) == 0, let id = record.id,
              record.json["stockLot"]?.stringValue != nil else { return record }
        let peers = records.filter { $0.json["stockLot"] == record.json["stockLot"] }
        return groups(peers, scope: .photos).first { $0.ids.contains(id) }?.representative ?? record
    }
}
