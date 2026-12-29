// 对照被拒绝的编辑和打开表单时同步到的副本，保留原输入供逐项核对。
import ObiCore
import ObiSync
import SwiftUI

extension CopyEditRoute {
    init(rejected: PendingOperation, row: JSONValue) {
        let kind: CopyEditKind = switch rejected.path {
        case "/api/records/correction": .correction
        case "/api/records": .purchase
        default: .metadata
        }
        self.init(kind: kind, record: Record(row), rejected: rejected)
    }
}

struct RejectedEditComparison: View {
    let operation: PendingOperation
    let record: Record

    private static let labels = [
        "title": "专辑名", "artist": "艺人", "catalogNumber": "唱片编号", "version": "版本",
        "pressing": "压片", "note": "副本备注", "noteAlbum": "专辑备注", "storage": "存放位置",
        "price": "买入价", "currency": "币种", "date": "买入日期", "fees": "手续费",
        "buyPostage": "运费", "coupon": "优惠", "location": "购买渠道", "obi": "侧标",
        "photos": "实物照片", "packaging": "包装", "cover": "封面", "vinyl": "黑胶",
        "releaseInfo": "发行资料", "countryOverride": "地区", "barcode": "条码", "matrix": "内圈刻码"
    ]

    var differences: [Difference] {
        guard let body = try? JSONValue(data: operation.body) else { return [] }
        return (body.objectMembers ?? []).flatMap { member -> [Difference] in
            let key = member.key
            guard !["id", "revision", "actual", "coverSource"].contains(key) else { return [] }
            let current = key == "catalogNumber" ? record.json["releaseInfo"]?[key] : record.json[key]
            if ["price", "fees", "coupon", "buyPostage"].contains(key),
               let original = Money(json: member.value), let synced = Money(json: current) {
                let originalUnit = key == "fees" ? Currency.cny : body["currency"]?.stringValue.flatMap(Currency.init(rawValue:))
                let currentUnit = key == "fees" ? Currency.cny : record.currency
                if original.decimal == synced.decimal && originalUnit == currentUnit { return [] }
                return [Difference(id: key, original: amount(original, originalUnit), current: amount(synced, currentUnit))]
            }
            if key == "photos" {
                return [Difference(id: key, original: "\(member.value.arrayValues?.count ?? 0) 张，请重新核对顺序",
                                   current: "\(record.photoCount ?? 0) 张")]
            }
            return compare(key, member.value, current)
        }
    }

    private func amount(_ money: Money, _ currency: Currency?) -> String {
        guard let currency else { return money.original }
        return money.original + (currency == .jpy ? " 円" : " 元")
    }

    private func compare(_ key: String, _ input: JSONValue?, _ current: JSONValue?) -> [Difference] {
        if input == current { return [] }
        if input?.objectMembers != nil || current?.objectMembers != nil {
            let keys = Set((input?.objectMembers ?? []).map(\.key) + (current?.objectMembers ?? []).map(\.key))
            return keys.sorted().flatMap { compare(key + "." + $0, input?[$0], current?[$0]) }
        }
        return [Difference(id: key, original: display(input, key), current: display(current, key))]
    }

    private func display(_ value: JSONValue?, _ key: String) -> String {
        switch value {
        case .string(let text):
            if text.hasPrefix("data:") { return "本地图片" }
            if text.isEmpty { return "空白" }
            return key == "date" ? LedgerDate.day(text) : key.hasSuffix("releaseDate") ? LedgerDate.release(text) : text
        case .number(let number): return number
        case .bool(let flag): return flag ? "是" : "否"
        case .array(let items): return "\(items.count) 项，请逐项核对"
        default: return "—"
        }
    }

    struct Difference: Identifiable {
        let id: String
        let original: String
        let current: String
    }

    var body: some View {
        Section {
            ForEach(differences) { field in
                VStack(alignment: .leading, spacing: 4) {
                    Text(field.id.split(separator: ".").map { Self.labels[String($0)] ?? String($0) }
                        .joined(separator: " · ")).obiType(.body, .semibold)
                    Text("上次输入　\(field.original)")
                    Text("同步值　\(field.current)").foregroundStyle(ObiInk.muted)
                }
                .textSelection(.enabled)
            }
        } header: {
            Text(record.title ?? operation.summary).obiSectionTitle()
        } footer: {
            Text("下方表单使用同步值。保存后替换原操作，取消可保留原输入。")
        }
    }
}
