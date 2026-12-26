// 服务器给等汇率的包裹补价，会推进包裹内副本的版本号，也会改包裹金额。这不是用户的改动，合并时要与真正的冲突分开（D-074）。
import Foundation
import ObiCore

enum LocalSettlement {
    /// 补价后可以照常合并的资料。
    struct Settled {
        /// 只因补价而变的指纹键。
        var keys: Set<String> = []
        /// 副本编号到版本号要加的数。
        var shifts: [String: Int] = [:]
        /// 副本编号到补价前的额外费用。
        var fees: [String: String] = [:]
    }

    /// 记下还在等汇率的包裹和其中的副本，内容指纹不含补价会改的字段。
    static func waiting(records: [JSONValue], shipments: [JSONValue]) -> JSONValue {
        let packages = shipments.compactMap { LocalRow($0) }.filter(LocalRates.isPending)
        let inside = Set(packages.flatMap { $0[rows: "items"].map { $0.text("recordId") } })
        return LocalRow(dictionaryLiteral:
            ("shipments", .object(packages.map { JSONMember($0.id, .string(content(package: $0))) })),
            ("records", .object(records.compactMap { LocalRow($0) }.filter { inside.contains($0.id) }.map { row in
                JSONMember(row.id, .object([JSONMember("revision", .int(row.revision)), JSONMember("fees", .string(row.text("fees"))),
                                            JSONMember("content", .string(content(record: row)))]))
            }))).json
    }

    /// 找出从那以后只补了价的资料。用户另外改过的不在内。
    static func settled(since waiting: JSONValue?, records: [JSONValue], shipments: [JSONValue]) -> Settled {
        var result = Settled()
        guard let before = LocalRow(waiting?["records"]), !before.members.isEmpty else { return result }
        var shares: [String: Decimal] = [:]
        for package in shipments.compactMap({ LocalRow($0) }) {
            guard !LocalRates.isPending(package), package.status != "cancelled" else { continue }
            for item in package[rows: "items"] { shares[item.text("recordId")] = LocalMoney.shipShare(item) }
            if waiting?["shipments"]?[package.id]?.stringValue == content(package: package) { result.keys.insert("shipment:" + package.id) }
        }
        let rows = Dictionary(records.compactMap { LocalRow($0) }.map { ($0.id, $0) }) { $1 }
        for member in before.members {
            guard let row = rows[member.key], let share = shares[member.key], let revision = member.value["revision"]?.intValue,
                  row.revision > revision, member.value["content"]?.stringValue == content(record: row),
                  LocalMoney.stored(row["fees"]) == LocalMoney.stored(member.value["fees"]) + share else { continue }
            result.keys.insert("record:" + member.key)
            result.shifts[member.key] = row.revision - revision
            result.fees[member.key] = member.value["fees"]?.stringValue
        }
        return result
    }

    private static func content(record row: LocalRow) -> String {
        LocalBase.digest(LocalRow(LocalSeed.record(row.json).without("revision", "fees"))?.json)
    }

    /// 补价前后都不变的部分：原币金额、币种、专辑与其他资料。
    private static func content(package: LocalRow) -> String {
        var row = package
        for (key, _, _) in ShipmentMoney.names { row[key + "Original"] = package[key + "Original"] ?? package[key] }
        row[rows: "items"] = package[rows: "items"].map { LocalRow($0.without("fee", "packing", "duty")) ?? $0 }
        return LocalBase.digest(LocalRow(row.without("cost", "packing", "duty", "ratePending", "rateQuote"))?.json)
    }
}
