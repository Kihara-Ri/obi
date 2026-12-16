// 唱片店按完整条码查询当前副本。作品和发行版不能凭名称合并，委托仅作核对提示。
import Foundation
import ObiCore
import ObiEntry
import ObiReserve

struct StoreCheck: Equatable {
    enum Finding: Equatable { case owned, history, missing }
    let code: String
    let copies: [ShelfEntry]
    let leads: [ReserveTarget]

    var finding: Finding {
        if copies.contains(where: { $0.record.collected }) { return .owned }
        return copies.isEmpty ? .missing : .history
    }

    static func digits(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace && $0 != "-" }
    }

    static func key(_ value: String) -> String? {
        let code = digits(value)
        guard barcodeError(code).isEmpty else { return nil }
        return code.count == 12 ? "0" + code : code
    }

    init?(_ raw: String, records: [JSONValue], targets: [ReserveTarget]) {
        guard let key = Self.key(raw) else { return nil }
        code = Self.digits(raw)
        let hits = records.compactMap { row -> ShelfEntry? in
            let record = Record(row)
            guard record.status != .trash, let info = record.releaseInfo else { return nil }
            let codes = [info.barcode ?? ""] + (info.barcodes ?? [])
            guard codes.contains(where: { Self.key($0) == key }) else { return nil }
            return ShelfEntry(record)
        }
        copies = hits.sorted { ($0.record.date ?? "") > ($1.record.date ?? "") }
        leads = targets.filter { target in
            guard target.item.status == .wanted else { return false }
            let title = ReserveRules.normalized(target.item.title)
            let artist = ReserveRules.normalized(target.item.artist)
            return !title.isEmpty && hits.contains { entry in
                ReserveRules.normalized(entry.record.title ?? "") == title &&
                    (artist.isEmpty || artist == ReserveRules.normalized(entry.record.artist ?? ""))
            }
        }
    }

    static func status(_ record: Record) -> String {
        switch record.status {
        case .domestic: "国内库存"
        case .overseas: "海外库存"
        case .transit: "在途"
        case .shipping: "售出中"
        case .sold: "已售"
        default: "状态待核对"
        }
    }

    static func price(_ record: Record) -> String? {
        guard let currency = record.currency, let price = record.price else { return nil }
        return price.formatted(as: currency)
    }
}

// 历史仅存本次窗口内的条码。切换记录时重新读取当前副本。
struct StoreHistory {
    private(set) var codes: [String] = []

    mutating func visit(_ raw: String) {
        guard let key = StoreCheck.key(raw) else { return }
        codes.removeAll { StoreCheck.key($0) == key }
        codes.insert(StoreCheck.digits(raw), at: 0)
        if codes.count > 20 { codes.removeLast() }
    }
}

// 键盘结束编辑时可能把相同的文字再写回一次，只有输入内容真正变化才清除查重结果。
struct StoreSubmission {
    private var submitted: String?
    private(set) var result: StoreCheck?
    private(set) var error: String?

    init() {}

    init(_ value: String, result: StoreCheck?) {
        let code = StoreCheck.digits(value)
        submitted = code
        self.result = result
        if result == nil { error = barcodeError(code) }
    }

    mutating func edited(_ value: String) {
        guard let submitted, StoreCheck.digits(value) != submitted else { return }
        self = StoreSubmission()
    }
}
