// 对齐网页账本的月份归属和库存分段，金额只汇总服务端派生值。
import Foundation
import ObiCore

struct LedgerMonth: Equatable, Identifiable {
    let id: String
    var buy: Decimal = 0
    var buyCount = 0
    var buyUnknown = 0
    var net: Decimal = 0
    var profit: Decimal = 0
    var sold = 0
    var unknownCost = 0
    var returned = 0
    var loss: Decimal = 0
    var knownNet: Decimal = 0

    var hasRealizedSales: Bool { sold > 0 || returned > 0 }
}

struct StockCount: Equatable, Identifiable {
    let id: String
    let count: Int
}

enum LedgerStatistics {
    static func months(records: [Record], sales: [Sale]) -> [LedgerMonth] {
        var months: [String: LedgerMonth] = [:]

        for record in records where record.status != .trash {
            guard let key = monthKey(record.date) else { continue }
            var month = months[key, default: LedgerMonth(id: key)]
            month.buyCount += 1
            if let cost = record.cost {
                month.buy += cost.decimal
            } else {
                month.buyUnknown += 1
            }
            months[key] = month
        }

        for sale in sales {
            let date: String?
            switch sale.status {
            case "complete":
                date = sale.receivedDate?.whenFilled ?? sale.date
            case "returned":
                date = sale.refundDate?.whenFilled ?? sale.date
            case "refunded" where sale.unshipped != true:
                date = sale.receivedDate?.whenFilled ?? sale.refundDate?.whenFilled ?? sale.date
            default:
                continue
            }
            guard let key = monthKey(date) else { continue }
            var month = months[key, default: LedgerMonth(id: key)]
            if sale.status == "returned" { month.returned += 1 }

            for item in sale.items ?? [] {
                if sale.status != "returned" {
                    month.sold += 1
                    if let net = item.net { month.net += net.decimal }
                    if item.profit == nil { month.unknownCost += 1 }
                    else if let net = item.net { month.knownNet += net.decimal }
                } else if let loss = item.profit {
                    month.loss += loss.decimal
                }
                if let profit = item.profit { month.profit += profit.decimal }
            }
            months[key] = month
        }

        return months.values.sorted { $0.id < $1.id }
    }

    static func stock(records: [JSONValue], circulation: Bool) -> [StockCount] {
        let groups = RecordGroups(records: records)
        if !circulation {
            return [StockCount(id: "收藏", count: groups.domesticShelf(circulationEnabled: false).count)]
        }
        return [
            StockCount(id: "海外库存", count: groups.count(in: .overseas)),
            StockCount(id: "海外在途", count: groups.count(in: .transit)),
            StockCount(id: "国内库存", count: groups.count(in: .domestic))
        ]
    }

    private static func monthKey(_ date: String?) -> String? {
        guard let date = date?.whenFilled else { return nil }
        return String(date.prefix(7))
    }
}

func formatAmount(_ amount: Decimal, currency: Currency = .cny) -> String {
    let style = Decimal.FormatStyle(locale: Locale(identifier: "zh_CN"))
        .precision(.fractionLength(currency == .cny ? 2 : 0))
        .rounded(rule: .toNearestOrAwayFromZero)
    let text = amount.formatted(style)
    return currency == .cny ? "¥" + text : text + " 円"
}

func chartCents(_ amount: Decimal) -> Int? {
    // Swift Charts 的数值轴接收整数。服务器金额按分汇总，转换仅发生在绘图边界。
    let scaled = amount * 100
    return Int(NSDecimalNumber(decimal: scaled).stringValue)
}
