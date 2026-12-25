// 打包运输、改期、增减与签收。对照 storage.py 的 ship、update_shipment、shipment_action。
import Foundation
import ObiCore

extension LocalStore {
    func ship(_ body: LocalRow) throws -> JSONValue {
        try requireModule("circulation")
        let money = try ShipmentMoney.prepare(self, before: nil, body: body)
        let ids = body.uniqueIDs("ids")
        try ensure(!ids.isEmpty, "请选择要运输的专辑")
        let currency = body["currency"].truthy ? body.text("currency") : "CNY"
        let method = body.text("method").stripped
        try ensure(!method.isEmpty && method.pyLength <= 50, "请填写运输方式")
        let date = try LocalDay.clean(body["date"], "发货日期")
        var package: LocalRow = ["id": .string(newID()), "method": .string(method), "date": .string(date),
                                 "currency": .string(currency), "note": .string(body.text("note")), "status": .string("transit"),
                                 "arrivedDate": .string(""), "createdAt": .string(stamp)]
        let picked = try ids.map { try get(.records, .string($0)) }
        try ensure(picked.allSatisfy { $0.status == "overseas" }, "只有海外库存的专辑能打包运输")
        let batch = try freeBatch(date, own: nil)
        package["batch"] = .string(batch)
        package["nextLabel"] = .int(picked.count + 1)
        var items: [LocalRow] = []
        for (index, var row) in Self.labelOrder(picked).enumerated() {
            row.merge(["previousStatus": .string("overseas"), "status": .string("transit"),
                       "shipmentId": .string(package.id), "label": .string(Self.label(batch, index + 1))])
            try put(.records, row)
            items.append(["recordId": .string(row.id), "fee": .string("0.00"), "feeOriginal": .string("0.00")])
        }
        package[rows: "items"] = items
        try split(&package, money: money, reprice: true)
        try put(.shipments, package)
        var event: LocalRow = ["id": .string(package.id), "count": .int(items.count), "cost": package["cost"]!, "packing": package["packing"]!]
        event["duty"] = package["duty"]
        try audit("打包运输", event)
        return LocalRow(dictionaryLiteral: ("id", .string(package.id))).json
    }

    func updateShipment(_ body: LocalRow) throws -> JSONValue {
        try requireModule("circulation")
        var package = try get(.shipments, body["id"])
        let old = package
        let money = try ShipmentMoney.prepare(self, before: old, body: body)
        try ensure(package.status != "cancelled", "已撤销的包裹不能修改")
        if body.has("method") {
            let method = body.text("method").stripped
            try ensure(!method.isEmpty && method.pyLength <= 50, "请填写运输方式")
            package["method"] = .string(method)
        }
        if body.has("note") { package["note"] = .string(body.text("note")) }
        if body.has("date") { package["date"] = .string(try LocalDay.clean(body["date"], "发货日期")) }
        let drop = body.uniqueIDs("remove"), add = body.uniqueIDs("add")
        try ensure(drop.isEmpty && add.isEmpty || package.status == "transit", "只有在途包裹能增减专辑；已签收的请先回滚签收")
        var items = package[rows: "items"]
        let have = Set(items.map { $0.text("recordId") })
        try ensure(drop.allSatisfy(have.contains), "要移出的专辑不在这个包裹里，请刷新页面")
        try ensure(!add.contains(where: have.contains), "要添加的专辑已在包裹里，请刷新页面")
        for id in drop {
            let index = items.firstIndex { $0.text("recordId") == id }!
            try release(items.remove(at: index))
        }
        package[rows: "items"] = items
        if body.has("date") { try moveBatch(&package) }
        for var row in Self.labelOrder(try add.map { try get(.records, .string($0)) }) {
            try ensure(row.status == "overseas", "只有海外库存的专辑能加入包裹")
            row.merge(["previousStatus": .string("overseas"), "status": .string("transit"), "shipmentId": .string(package.id)])
            row.bump()
            if package["batch"].truthy {
                let next = package["nextLabel"]?.intValue ?? 1
                row["label"] = .string(Self.label(package.text("batch"), next))
                package["nextLabel"] = .int(next + 1)
            }
            try put(.records, row)
            items.append(["recordId": .string(row.id), "fee": .string("0.00"), "feeOriginal": .string("0.00"),
                          "packing": .string("0.00"), "packingOriginal": .string("0.00")])
        }
        try ensure(!items.isEmpty, "包裹至少留一张专辑；要清空请撤销这个包裹")
        package[rows: "items"] = items
        if money.reprice || !drop.isEmpty || !add.isEmpty { try split(&package, money: money, reprice: money.reprice) }
        try put(.shipments, package)
        try audit("修改运输", ["before": old.json, "after": package.json])
        return .object([JSONMember("ok", .bool(true))])
    }

    func shipmentAction(_ body: LocalRow) throws -> JSONValue {
        try requireModule("circulation")
        var package = try get(.shipments, body["id"])
        let old = package, action = body.text("action")
        var records = try package[rows: "items"].map { try get(.records, $0["recordId"]) }
        switch action {
        case "arrive":
            try ensure(package.status == "transit", "只有在途包裹能签收")
            package["status"] = .string("arrived")
            package["arrivedDate"] = .string(try LocalDay.clean(body["date"], "签收日期"))
            try ensure(records.allSatisfy { $0.status == "transit" }, "包裹状态与专辑不一致，请刷新页面")
            for index in records.indices { try move(&records[index], to: "domestic") }
        case "undo_arrive":
            try ensure(package.status == "arrived", "只有已签收的包裹能回滚")
            let names = ["overseas": "海外库存", "transit": "海外在途", "shipping": "售出中", "sold": "已售出", "trash": "回收站"]
            let stuck = records.filter { $0.status != "domestic" }
            try ensure(stuck.isEmpty, stuck.prefix(5).map {
                "《\($0["title"].truthy ? $0.text("title") : "未命名")》（\(names[$0.status] ?? $0.status)）"
            }.joined(separator: "、") + (stuck.count > 5 ? " 等 \(stuck.count) 张" : "") + "不在国内库存，无法回滚；请先处理这些专辑")
            package["status"] = .string("transit")
            package["arrivedDate"] = .string("")
            for index in records.indices { try move(&records[index], to: "transit") }
        case "cancel":
            try ensure(package.status == "transit", "包裹已签收，不能撤销运输")
            for (item, row) in zip(package[rows: "items"], records) where row.status == "transit" { try release(item) }
            package["status"] = .string("cancelled")
        default: throw LocalRuleError.invalid("不支持的操作")
        }
        try put(.shipments, package)
        try audit("运输 " + action, ["before": old.json, "after": package.json])
        return .object([JSONMember("ok", .bool(true))])
    }

    private func move(_ row: inout LocalRow, to status: String) throws {
        row["status"] = .string(status)
        row.bump()
        try put(.records, row)
    }

    /// 移出包裹：退回这张的运输分摊，编号作废。
    private func release(_ item: LocalRow) throws {
        var row = try get(.records, item["recordId"])
        row["fees"] = LocalMoney.json(max(LocalMoney.stored(row["fees"]) - LocalMoney.shipShare(item), 0))
        row["status"] = .string("overseas")
        row.remove("shipmentId", "label")
        row.bump()
        try put(.records, row)
    }

    // MARK: 批次与编号

    static func label(_ batch: String, _ number: Int) -> String { batch + "-" + (number < 10 ? "0" : "") + String(number) }

    static func labelOrder(_ records: [LocalRow]) -> [LocalRow] {
        let keyed = records.enumerated().map { ($0.offset, $0.element.text("artist").folded, $0.element.text("title").folded, $0.element) }
        return keyed.sorted { a, b in
            if !a.1.same(b.1) { return a.1.precedes(b.1) }
            return a.2.same(b.2) ? a.0 < b.0 : a.2.precedes(b.2)
        }.map(\.3)
    }

    private func freeBatch(_ date: String, own: LocalRow?) throws -> String {
        let base = date.replacingOccurrences(of: "-", with: "").dropFirst(2)
        if let code = own?["previousBatches"]?.arrayValues?.compactMap(\.stringValue).first(where: { $0.prefix(6) == base }) { return code }
        let taken = Set(try rows(.shipments).flatMap { row in
            [row.text("batch")] + (row["previousBatches"]?.arrayValues?.compactMap(\.stringValue) ?? [])
        })
        for suffix in [""] + "BCDEFGHJKLMNPQRSTUVWXYZ".map(String.init) where !taken.contains(base + suffix) { return base + suffix }
        throw LocalRuleError.invalid("同一天的运输批次太多")
    }

    /// 改发货日期换批次号，批内尾号不变，原批次号只留给原包裹。
    private func moveBatch(_ package: inout LocalRow) throws {
        let old = package.text("batch")
        let base = package.text("date").replacingOccurrences(of: "-", with: "").dropFirst(2)
        guard !old.isEmpty, old.prefix(6) != base else { return }
        let new = try freeBatch(package.text("date"), own: package)
        let earlier = package["previousBatches"]?.arrayValues?.compactMap(\.stringValue).filter { $0 != new } ?? []
        package["previousBatches"] = .strings(earlier + [old])
        package["batch"] = .string(new)
        for item in package[rows: "items"] {
            var row = try get(.records, item["recordId"])
            guard row.text("shipmentId") == package.id else { continue }
            let label = row.text("label")
            try ensure(label.hasPrefix(old + "-") && label.dropFirst(old.count + 1).allSatisfy(\.isNumber), "包裹内的副本编号异常，无法改期")
            row["label"] = .string(new + label.dropFirst(old.count))
            row.bump()
            try put(.records, row)
        }
    }
}
