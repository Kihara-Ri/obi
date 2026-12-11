// 从本地副本读取库存分组、检索结果与稳定的导航标识。
import Foundation
import ObiCore

struct LedgerModules: Equatable {
    let acquisition: Bool
    let trading: Bool
    let circulation: Bool

    init(_ snapshot: LedgerSnapshot) {
        let modules = snapshot.modules.map(Modules.init)
        // 未配置的旧账本保留所有原有模块，与 web/src/core/modules.ts 的默认值一致。
        acquisition = modules?.acquisition ?? true
        trading = modules?.trading ?? true
        circulation = modules?.circulation ?? true
    }
}

struct CopyLink: Hashable {
    // LedgerSnapshot 按 UTF-8 字节识别副本，Swift String 比较会合并规范等价字符。
    let id: [UInt8]

    init(_ raw: String) { id = Array(raw.utf8) }
}

struct ShelfEntry: Identifiable, Equatable {
    let id: CopyLink
    let record: Record

    init?(_ record: Record) {
        guard let id = record.id else { return nil }
        self.id = CopyLink(id)
        self.record = record
    }
}

enum InventorySearch {
    static func filter(_ records: [Record], query: String) -> [Record] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return records }

        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        let labelKey = normalizedCode(query)
        let wholeLabel = labelKey.wholeMatch(of: /[0-9]{6}[a-z]?[0-9]{2,3}/) != nil
        return records.filter { record in
            let info = record.releaseInfo
            let label = record.label.map(normalizedCode) ?? ""
            if wholeLabel && label == labelKey { return true }
            let text = [record.title, record.artist].compactMap { $0 }
            let codes = ([info?.catalogNumber, info?.barcode].compactMap { $0 } + (info?.barcodes ?? []))
                .map(normalizedCode)
            return terms.allSatisfy { term in
                if text.contains(where: { $0.range(of: term, options: options) != nil }) { return true }
                let code = normalizedCode(term)
                return !code.isEmpty && (codes.contains(where: { $0.contains(code) })
                                            || (!wholeLabel && label.contains(code)))
            }
        }
    }

    private static func normalizedCode(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .filter { $0.isLetter || $0.isNumber }
    }
}

extension String {
    var whenFilled: String? {
        let content = trimmingCharacters(in: .whitespacesAndNewlines)
        return content.isEmpty ? nil : content
    }
}
