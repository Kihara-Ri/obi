// 本机导出库存与销售 CSV，列与服务器导出一致。对照 server/export_csv.py。
import Foundation
import ObiCore

enum LocalCSV {
    private static let saleStatus = ["shipping": "售出中", "complete": "已售出", "cancelled": "已撤销", "returned": "已退货", "refunded": "已退款"]
    private static let recordStatus = ["overseas": "海外库存", "transit": "海外在途", "domestic": "国内库存",
                                       "shipping": "售出中", "sold": "已售出", "trash": "回收站"]

    static func sales(_ state: LocalState) -> Data {
        var rows = [["售出日期", "到账日期", "状态", "专辑", "艺人", "分摊成交价", "分摊平台扣费", "分摊寄出运费", "分摊打包费", "退款",
                     "寄回运费", "到手金额", "利润", "渠道", "订单号", "买家地址", "币种", "原币成交价"]]
        let records = Dictionary(state.records.map { ($0.id, $0) }) { $1 }
        for sale in state.sales {
            for item in sale[rows: "items"] {
                let record = records[item.text("recordId")] ?? [:]
                func amount(_ key: String) -> String { item.has(key) ? cell(item[key]) : "0" }
                rows.append([cell(sale["date"]), cell(sale["receivedDate"]), saleStatus[sale.status] ?? sale.status,
                             cell(record["title"]), cell(record["artist"]), cell(item["gross"]), cell(item["fees"]),
                             amount("postage"), amount("packing"), amount("refund"), amount("returnPostage"), cell(item["net"]),
                             item["profit"] == .null ? "成本待补" : cell(item["profit"])]
                    + ["channel", "orderId", "address", "currency"].map { cell(sale[$0]) } + [cell(item["grossOriginal"])])
            }
        }
        return encode(rows)
    }

    static func albums(_ state: LocalState) -> Data {
        var rows = [["专辑", "艺人", "状态", "上架", "购买日期", "渠道", "碟盒", "版次", "侧标", "币种", "买入金额", "买入运费", "优惠",
                     "100日元兑人民币", "实际人民币支出", "额外买入费用", "人民币成本", "笔记", "存放位置", "上架平台", "商品链接",
                     "唱片编号", "条码", "厂牌", "发行地区", "本版发行日期", "发行版本", "介质", "碟数", "内圈刻码", "可见附件", "照片可见情况", "曲目"]]
        for row in state.records {
            let info = LocalRow(row["releaseInfo"]) ?? [:]
            let fields = ["date", "location", "version", "pressing", "obi", "currency", "price", "buyPostage", "coupon", "rate", "actual",
                          "fees", "cost", "note", "storage", "listingChannel", "listingUrl"]
            let release = ["catalogNumber", "barcode", "label", "country", "releaseDate", "edition", "format", "discCount",
                           "matrix", "extras", "observations"]
            let tracks = info["tracklist"]?.arrayValues?.compactMap(\.stringValue).joined(separator: "\n") ?? ""
            rows.append([cell(row["title"]), cell(row["artist"]), recordStatus[row.status] ?? row.status, row["listed"].truthy ? "是" : ""]
                + fields.map { ["buyPostage", "coupon"].contains($0) && !row.has($0) ? "0.00" : cell(row[$0]) }
                + release.map { cell(info[$0]) } + [cell(.string(tracks))])
        }
        return encode(rows)
    }

    /// 以公式符号开头的内容前面加引号，避免表格软件当公式执行。
    private static func cell(_ value: JSONValue?) -> String {
        let text = value == .null ? "" : value.pythonText
        guard let first = text.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first) else { return text }
        return "'" + text
    }

    private static func encode(_ rows: [[String]]) -> Data {
        let lines = rows.map { row in
            row.map { text in
                text.unicodeScalars.contains { ",\"\r\n".unicodeScalars.contains($0) }
                    ? "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : text
            }.joined(separator: ",") + "\r\n"
        }
        return Data(("\u{feff}" + lines.joined()).utf8)
    }
}
