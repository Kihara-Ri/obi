// 收货、撤销、退款与寄回运费。对照 storage.py 的 sale_action。
import Foundation
import ObiCore

extension LocalStore {
    func saleAction(_ body: LocalRow) throws -> JSONValue {
        try requireModule("trading")
        if body.text("action") == "ship" {
            try shipSales(body.uniqueIDs("ids"), date: body["date"], postage: body["postage"])
            return Self.done
        }
        var sale = try get(.sales, body["id"])
        let old = sale, action = body.text("action")
        var event = "销售 " + action
        switch action {
        case "undo_refund": try undoRefund(&sale)
        case "return_postage":
            try ensure(sale.status == "returned", "只有已退货的交易能填寄回运费")
            try setReturnPostage(&sale, try postage(body))
            event = "修改寄回运费"
        default:
            try ensure(sale.status != "complete" || action == "refund", "已确认收货，只能修改销售费用或登记退款、退货")
            try ensure(["shipping", "complete"].contains(sale.status), "这笔交易已处理，不能重复操作")
            switch action {
            case "terms": try SaleProgressRules.setTerms(&sale, body, name: customerName)
            case "pay_balance": try SaleProgressRules.payBalance(&sale, body["date"])
            case "receive":
                try ensure(!sale["awaitingShip"].truthy, "这笔交易还没登记发货，请先登记发货")
                sale["status"] = .string("complete")
                sale["receivedDate"] = .string(try LocalDay.clean(body["date"], "到账日期"))
                SaleProgressRules.settle(&sale)
                try eachRecord(of: sale) { $0["status"] = .string("sold") }
            case "cancel":
                sale["status"] = .string("cancelled")
                try undeliver(sale.id)
                sale.remove("xianyuSettlement")
                try eachRecord(of: sale) { Self.sendBack(&$0, toOrigin: true) }
            case "refund": try refund(&sale, body)
            default: throw LocalRuleError.invalid("不支持的操作")
            }
        }
        try put(.sales, sale)
        try audit(event, ["before": old.json, "after": sale.json])
        return Self.done
    }

    private func postage(_ body: LocalRow) throws -> Decimal {
        body["returnPostage"].truthy ? try LocalMoney.required(body["returnPostage"], "寄回运费") : 0
    }

    private func eachRecord(of sale: LocalRow, _ change: (inout LocalRow) throws -> Void) throws {
        for item in sale[rows: "items"] {
            var row = try get(.records, item["recordId"])
            try change(&row)
            row.bump()
            try put(.records, row)
        }
    }

    private static func sendBack(_ row: inout LocalRow, toOrigin: Bool) {
        let origin = row.text("previousStatus")
        row["status"] = .string(toOrigin && ["overseas", "domestic"].contains(origin) ? origin : "domestic")
        row.remove("saleId")
    }

    private func refund(_ sale: inout LocalRow, _ body: LocalRow) throws {
        let amount = try LocalMoney.required(body["refund"], "退款总额")
        try ensure(amount <= LocalMoney.stored(sale["gross"]), "退款不能超过买家支付总额")
        let shares = try LocalMoney.allocate(amount, sale[rows: "items"].map { LocalMoney.stored($0["gross"]) })
        // 还没发货就退款：费用没有发生，清零并留底。已发货退回：费用与寄回运费记为损失。都不是：只退款，买家留着专辑。
        let unshipped = body["unshipped"] == .bool(true), returned = body["returned"] == .bool(true) && !unshipped
        let settled = sale.status == "complete"
        if settled {
            try ensure(!unshipped, "买家已经收货，请选择退货或仅退款")
            if !sale["receivedDate"].truthy { sale["receivedDate"] = sale["date"] }
            try ensure(try LocalDay.clean(body["date"], "退款日期") >= sale.text("receivedDate"), "退款日期不能早于到账日期")
        }
        sale["status"] = .string(returned ? "returned" : "refunded")
        sale["refundDate"] = .string(try LocalDay.clean(body["date"], "退款日期"))
        if !settled { sale.remove("xianyuSettlement") }
        if returned { try setReturnPostage(&sale, try postage(body)) }
        var items = sale[rows: "items"]
        if unshipped {
            let keys = Self.shared.flatMap { [$0.0, $0.0 + "Original"] }
            func costs(_ row: LocalRow) -> JSONValue { .object(row.members.filter { keys.contains($0.key) }) }
            sale["unshipped"] = .bool(true)
            sale["refundKeptCosts"] = LocalRow(dictionaryLiteral: ("sale", costs(sale)), ("items", .array(items.map(costs)))).json
            for key in keys {
                if sale.has(key) { sale[key] = .string("0.00") }
                for index in items.indices where items[index].has(key) { items[index][key] = .string("0.00") }
            }
        }
        for index in items.indices { items[index]["refund"] = .string(shares[index]) }
        sale[rows: "items"] = items
        if returned || unshipped { try eachRecord(of: sale) { Self.sendBack(&$0, toOrigin: unshipped) } }
    }

    private func undoRefund(_ sale: inout LocalRow) throws {
        try ensure(["refunded", "returned"].contains(sale.status), "只有已退款或已退货的交易能撤销退款")
        let settled = sale["receivedDate"].truthy   // 收货后才退的，撤销后回到「已售出」
        if sale.status == "returned" || sale["unshipped"].truthy {
            let records = try sale[rows: "items"].map { try get(.records, $0["recordId"]) }
            try ensure(records.allSatisfy { ["overseas", "domestic"].contains($0.status) && !$0["saleId"].truthy },
                       "退回的专辑已再次售出、移动或删除，不能撤销")
            let id = sale.id
            try eachRecord(of: sale) { $0.merge(["status": .string(settled ? "sold" : "shipping"), "saleId": .string(id)]) }
        }
        var items = sale[rows: "items"]
        if let kept = LocalRow(sale["refundKeptCosts"]) {
            if let costs = LocalRow(kept["sale"]) { sale.merge(costs) }
            for (index, costs) in kept[rows: "items"].enumerated() where items.indices.contains(index) { items[index].merge(costs) }
        }
        for index in items.indices { items[index].remove("refund") }
        sale[rows: "items"] = items
        sale["status"] = .string(settled ? "complete" : "shipping")
        sale.remove("refundKeptCosts", "refundDate", "unshipped")
        try setReturnPostage(&sale, 0)
    }
}
