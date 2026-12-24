// 库存检索与稳定的副本导航标识，对照 web/src/{core/search.ts,pages/ShelfPage.tsx}。
import Foundation
import ObiCore
import ObiShelf

struct LedgerModules: Equatable {
    let showcase, galleryHome: Bool
    let acquisition: Bool
    let trading: Bool
    let circulation: Bool

    init(_ snapshot: LedgerSnapshot) {
        self.init(modules: snapshot.modules)
    }

    init(modules raw: JSONValue?) {
        let modules = raw.map(Modules.init)
        // 未配置的旧账本保留所有原有模块，与 web/src/core/modules.ts 的默认值一致。
        showcase = modules?.showcase == true
        galleryHome = showcase && modules?.startPage == "gallery"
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
        let search = ShelfSearch(query)
        return records.filter { search.score($0) != nil }
    }
}

extension String {
    var whenFilled: String? {
        let content = trimmingCharacters(in: .whitespacesAndNewlines)
        return content.isEmpty ? nil : content
    }
}

extension Record {
    var collected: Bool { status == .domestic || status == .overseas || status == .transit }
}
