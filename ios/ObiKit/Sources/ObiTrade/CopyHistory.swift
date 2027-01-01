// 流转记录：一张副本从买入到售出、发货、退回的每一步，全部由现有单据推出。对照 web/src/core/copy-history.ts，
// 两端用 contracts/copy-history.json 核对。单据上看不出的步骤随副本的 moves 下发（domain_copy_moves.py）。
import Foundation
import ObiCore

/// 流转记录中的一步。
public struct CopyHistoryStep: Equatable, Sendable {
    /// 决定图标的步骤类型。
    public enum Kind: String, Sendable { case buy, send, arrive, move, trash, sold, ship, received, back, refund, wait }
    /// 单据编号，点开看哪一批包裹、哪一笔交易。
    public enum Source: Equatable, Sendable { case shipment(String), sale(String) }

    /// 步骤类型。
    public let kind: Kind
    /// 步骤名称。
    public let title: String
    /// 详情页入口行上的短语。
    public let brief: String
    /// YYYY-MM-DD，接下来的步骤和没填日期的买入为空。
    public let date: String
    /// 渠道、金额等明细，逐项不断开。
    public let details: [String]
    /// 可以点开的单据。
    public let source: Source?
    /// 后来撤销了的步骤，默认收起。
    public let undone: Bool
    /// 接下来要发生的。
    public let next: Bool
    /// 未完成阶段的起算日，不作事件日期。
    public let waitingSince: String?

    init(_ kind: Kind, _ title: String, _ brief: String, _ date: String?, _ details: [String?] = [],
         source: Source? = nil, undone: Bool = false, next: Bool = false, waitingSince: String? = nil) {
        self.kind = kind
        self.title = title
        self.brief = brief
        self.date = String((date ?? "").prefix(10))
        self.details = details.compactMap { $0.flatMap(\.nonEmptyValue) }
        self.source = source
        self.undone = undone
        self.next = next
        self.waitingSince = waitingSince
    }
}

/// 一组步骤：入手，或某一次售出。
public struct CopyHistoryGroup: Equatable, Sendable, Identifiable {
    /// 「start」或销售单编号。
    public let id: String
    /// 「入手」「第 1 次售出」。
    public let title: String
    /// 成本、到手或损失。
    public let note: String
    /// 按发生先后的步骤。
    public internal(set) var steps: [CopyHistoryStep]
}

/// 一张副本的流转记录。
public struct CopyHistory: Equatable, Sendable {
    /// 按发生先后：入手在前，之后每次售出一组。
    public let groups: [CopyHistoryGroup]

    /// 现在停在哪一步：最后一组里最后一个没撤销、已经发生的。
    public var current: CopyHistoryStep? {
        groups.reversed().lazy.compactMap { $0.steps.last { !$0.next && !$0.undone } }.first
    }

    /// 从副本、销售单和包裹推出。一次售出退回之后再调库、再运输，仍算在那一组里。
    public init(record: Record, sales: [Sale], shipments: [Shipment], acquisition: Bool, trading: Bool) {
        let id = record.id ?? ""
        let mine = trading ? sales.compactMap { sale in sale.items?.first { $0.recordId == id }.map { (sale, $0) } } : []
        let live = mine.filter { $0.0.status != "cancelled" }
            .sorted { ($0.0.date ?? "", $0.0.createdAt ?? "") < ($1.0.date ?? "", $1.0.createdAt ?? "") }
        let cost = record.cost.map { "成本 " + $0.formatted(as: .cny) } ?? "成本待补"
        var groups = [CopyHistoryGroup(id: "start", title: "入手", note: acquisition ? cost : "",
                                       steps: [Self.buy(record, acquisition: acquisition)])]
        groups += live.enumerated().map { index, pair in
            CopyHistoryGroup(id: pair.0.id ?? "", title: "第 \(index + 1) 次售出", note: Self.note(pair.0, pair.1),
                             steps: Self.steps(pair.0, pair.1))
        }
        // 专辑回到手里之后的步骤，归到最近一次退回的那组。
        func home(_ date: String) -> Int {
            (live.lastIndex { sale, _ in
                (sale.status == "returned" || sale.unshipped == true) && sale.refundDate.nonEmpty.map { $0 <= date } == true
            } ?? -1) + 1
        }
        for shipment in shipments {
            guard let at = shipment.items?.firstIndex(where: { $0.recordId == id }) else { continue }
            groups[home(shipment.date ?? "")].steps += Self.steps(shipment, at: at)
        }
        for (sale, item) in mine where sale.status == "cancelled" { groups[home(sale.date ?? "")].steps += Self.steps(sale, item) }
        for move in record.json["moves"]?.arrayValues ?? [] {
            guard let kind = move["kind"]?.stringValue, let known = Self.moves[kind], let at = move["at"]?.stringValue,
                  trading || !["returned", "refunded"].contains(kind) else { continue }
            let owner = move["of"]?.stringValue.flatMap { of in groups.firstIndex { $0.id == of } }
            groups[owner ?? home(String(at.prefix(10)))].steps
                .append(CopyHistoryStep(known.0, known.1, known.2, at, undone: move["undone"]?.boolValue == true))
        }
        // 买入固定在最前：补填的买入日期可能晚于其他步骤，没填的也不该跑到后面。
        for index in groups.indices {
            let fixed = index == 0 ? 1 : 0, steps = groups[index].steps
            groups[index].steps = Array(steps.prefix(fixed)) + Self.ordered(Array(steps.dropFirst(fixed)))
        }
        self.groups = groups
    }

    /// 从同步快照里取这张副本的记录。
    public init(record: Record, in snapshot: LedgerSnapshot) {
        let modules = snapshot.modules.map(Modules.init)
        self.init(record: record, sales: snapshot.sales.map(Sale.init), shipments: snapshot.shipments.map(Shipment.init),
                  acquisition: modules?.acquisition ?? true, trading: modules?.trading ?? true)
    }

    private static let moves: [String: (CopyHistoryStep.Kind, String, String)] = [
        "overseas": (.move, "移到海外库存", "移到海外库存"), "domestic": (.move, "移到国内库存", "移到国内库存"),
        "trash": (.trash, "移入回收站", "移入回收站"), "arrived": (.arrive, "到国内", "到国内"),
        "returned": (.back, "买家退货", "买家退货"), "refunded": (.refund, "退款", "已退款"),
    ]

    /// 同一天的保持原来的先后。标准库的排序不保证稳定，带上序号比较。
    private static func ordered(_ steps: [CopyHistoryStep]) -> [CopyHistoryStep] {
        steps.enumerated().sorted { ($0.1.next ? 1 : 0, $0.1.date, $0.0) < ($1.1.next ? 1 : 0, $1.1.date, $1.0) }.map(\.1)
    }

    private static func some(_ label: String, _ money: Money?) -> String? {
        money.flatMap { $0.decimal == 0 ? nil : label + " " + $0.formatted(as: .cny) }
    }

    private static func buy(_ record: Record, acquisition: Bool) -> CopyHistoryStep {
        guard acquisition else { return CopyHistoryStep(.buy, "录入", "录入", record.createdAt) }
        let paid = record.price.flatMap { price in
            Money("\(price.decimal + (record.buyPostage?.decimal ?? 0) - (record.coupon?.decimal ?? 0))")
        }
        return CopyHistoryStep(.buy, "买入", "买入", record.date, [record.location, paid?.formatted(as: record.currency ?? .cny)])
    }

    private static func steps(_ shipment: Shipment, at index: Int) -> [CopyHistoryStep] {
        guard let item = shipment.items?[index] else { return [] }
        let cancelled = shipment.status == "cancelled", source = shipment.id.map(CopyHistoryStep.Source.shipment)
        let fee = item.fee.map { fee in
            let cny = fee.formatted(as: .cny)
            return "分摊 " + (shipment.currency == .jpy ? item.feeOriginal.map { "\($0.formatted(as: .jpy))（≈\(cny)）" } ?? cny : cny)
        }
        let sent = CopyHistoryStep(.send, "海外发出", "海外发出", shipment.date,
                                   [shipment.batch.nonEmpty.map { "批次 \($0) 第 \(index + 1) 张" }, shipment.method?.replacingOccurrences(of: " · ", with: "　"), fee],
                                   source: source, undone: cancelled)
        if cancelled { return [sent] }
        guard let arrived = shipment.arrivedDate.nonEmpty else {
            return [sent, CopyHistoryStep(.wait, "等国内签收", "", nil, source: source, next: true, waitingSince: shipment.date)]
        }
        let days = shipment.date.flatMap(TradeRules.dateValue).flatMap { from in
            TradeRules.dateValue(arrived).map { Int(($0.timeIntervalSince(from) / 86400).rounded()) }
        }
        return [sent, CopyHistoryStep(.arrive, "到国内", "到国内", arrived,
                                      [days.flatMap { $0 >= 0 ? "路上 \($0) 天" : nil }], source: source)]
    }

    private static func steps(_ sale: Sale, _ item: SaleItem) -> [CopyHistoryStep] {
        let sold = [sale.channel, item.gross?.formatted(as: .cny)], postage = some("寄出运费", item.postage)
        if sale.status == "cancelled" { return [CopyHistoryStep(.sold, "售出", "售出", sale.date, sold, undone: true)] }
        let source = sale.id.map(CopyHistoryStep.Source.sale), unshipped = sale.unshipped == true
        // 旧单没有发货日期，按售出时已经发出。没发货就退款的那次没有寄出。
        let merged = !sale.awaitingShip && sale.shippedDate == nil && !unshipped
        var steps = [merged ? CopyHistoryStep(.sold, "售出并发出", "已发给买家", sale.date, sold + [postage], source: source)
            : CopyHistoryStep(.sold, "售出", "已售出", sale.date, sold, source: source)]
        if let shipped = sale.shippedDate, !unshipped {
            steps.append(CopyHistoryStep(.ship, sale.isMerged ? "合并发给买家" : "发给买家", "已发给买家", shipped, [postage]))
        }
        if let received = sale.receivedDate.nonEmpty { steps.append(CopyHistoryStep(.received, "确认收货", "买家已收货", received)) }
        let refund = "退款 " + (item.refund ?? Money("0"))!.formatted(as: .cny), on = sale.refundDate.nonEmpty ?? sale.date
        switch sale.status {
        case "returned":
            steps.append(CopyHistoryStep(.back, "买家退货，回到库存", "买家退货", on, [refund, some("寄回运费", item.returnPostage)]))
        case "refunded":
            steps.append(CopyHistoryStep(.refund, unshipped ? "没发货就退款，专辑没有寄出" : "退款，专辑留给买家", "已退款", on, [refund]))
        case "shipping":
            let title = switch sale.stage { case .balance: "等买家付尾款"; case .ship: "等着发货"; case .sent: "等买家确认收货" }
            let start = sale.stage == .sent ? sale.shippedDate : sale.stage == .ship ? sale.balancePaid : nil
            steps.append(CopyHistoryStep(.wait, title, "", nil, next: true, waitingSince: start ?? sale.date))
        default: break
        }
        return steps
    }

    private static func note(_ sale: Sale, _ item: SaleItem) -> String {
        if sale.unshipped == true { return "已退款" }
        guard let net = item.net else { return "" }
        if sale.status == "returned" {
            return net.decimal < 0 ? "损失 " + (Money("\(-net.decimal)")?.formatted(as: .cny) ?? "") : ""
        }
        return (sale.status == "shipping" ? "预计到手 " : "到手 ") + net.formatted(as: .cny)
    }
}
