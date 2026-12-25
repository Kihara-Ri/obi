// 退出服务器时把账本留在手机上：写入副本、设置和图片，并记下此刻的样子供以后合并（D-074）。
import Foundation
import ObiCore

/// 留在本机的结果，缺图时由用户决定是否继续。
public struct LocalCopyReport: Sendable, Equatable {
    /// 没有取到的封面和照片数。
    public let missingImages: Int
    /// 「我喜欢」是否取到。
    public let hasFavorites: Bool

    /// 创建结果。
    public init(missingImages: Int, hasFavorites: Bool) {
        self.missingImages = missingImages
        self.hasFavorites = hasFavorites
    }
}

/// 一张要一起留下的图片。
struct LocalImage: Sendable {
    let path: String
    var query: [URLQueryItem] = []
    var photo: (record: String, index: Int)?
}

enum LocalSeed {
    static func record(_ json: JSONValue) -> LocalRow {
        LocalRow(LocalRow(json)?.without("cost", "rate", "rateQuote", "listingOrder", "xianyuItemId")) ?? [:]
    }

    static func sale(_ json: JSONValue) -> LocalRow {
        var row = LocalRow(json) ?? [:]
        row[rows: "items"] = row[rows: "items"].map { LocalRow($0.without("net", "profit")) ?? $0 }
        return row
    }

    static func images(_ snapshot: LedgerSnapshot) -> [LocalImage] {
        let covers = Set(snapshot.records.compactMap { $0["cover"]?.stringValue }.filter { $0.matches(RecordRules.coverPattern) })
        return covers.sorted().map { LocalImage(path: $0) } + snapshot.records.flatMap { row -> [LocalImage] in
            guard let id = row["id"]?.stringValue, let count = row["photoCount"]?.intValue, count > 0 else { return [] }
            let revision = String(row["photoRevision"]?.intValue ?? 0)
            return (0..<count).map { .init(path: "/api/photo/\(id)/\($0)", query: [.init(name: "photoRevision", value: revision)], photo: (id, $0)) }
        }
    }
}

extension LocalLedger {
    /// 在空目录里留下一份完整账本。`load` 取一张图片，取不到返回 nil。
    public static func copy(_ snapshot: LedgerSnapshot, favorites: Data?, origin: String, to directory: URL,
                            load: @escaping @Sendable (String, [URLQueryItem]) async -> Data?,
                            progress: @escaping @Sendable (Int, Int) async -> Void) async throws -> LocalCopyReport {
        let ledger = try LocalLedger(directory: directory), images = LocalSeed.images(snapshot)
        try await ledger.seed(snapshot, favorites: favorites, origin: origin)
        var next = images.makeIterator(), done = 0, missing = 0
        try await withThrowingTaskGroup(of: (LocalImage, Data?).self) { group in
            func start() { if let image = next.next() { group.addTask { (image, await load(image.path, image.query)) } } }
            for _ in 0..<6 { start() }
            while let (image, data) = try await group.next() {
                if try await ledger.keep(image, data: data) == false { missing += 1 }
                done += 1
                await progress(done, images.count)
                start()
            }
        }
        return LocalCopyReport(missingImages: missing, hasFavorites: favorites != nil)
    }

    private func keep(_ image: LocalImage, data: Data?) throws -> Bool {
        guard let photo = image.photo else {
            guard let data else { return false }
            try store.files.write(data, to: store.files.covers.appending(path: URL(filePath: image.path).lastPathComponent))
            return true
        }
        // 缺的照片也占住位置，其余照片的序号才不会错开。
        let name = try data.flatMap { data in try LocalFiles.ext(of: data).map { try store.files.save(photo: data, ext: $0) } }
        var names = try store.photoNames(photo.record)
        while names.count <= photo.index { names.append("") }
        names[photo.index] = name ?? ""
        try store.setLocal("photos:" + photo.record, .strings(names))
        return name != nil
    }

    func seed(_ snapshot: LedgerSnapshot, favorites: Data?, origin: String) throws {
        let marks = LocalBase.fingerprint(records: snapshot.records, sales: snapshot.sales,
                                          shipments: snapshot.shipments, settings: snapshot.settings)
        try store.transaction {
            for row in snapshot.records { try store.put(.records, LocalSeed.record(row)) }
            for row in snapshot.sales { try store.put(.sales, LocalSeed.sale(row)) }
            for row in snapshot.shipments { try store.put(.shipments, LocalRow(row) ?? [:]) }
            try store.importAudit(snapshot.audit)
            for key in LocalStore.settingKeys { try store.setMeta(key, snapshot.settings[key]) }
            if let modules = snapshot.modules {
                if modules["configured"] == .bool(true) { try store.setMeta("modules-v1", modules["enabled"]) }
                try store.setMeta("start-page-v1", modules["startPage"])
                try store.setLocal("modules", LocalBase.modules(modules))
            }
            if let favorites = favorites.flatMap({ try? JSONValue(data: $0) }) {
                try store.setMeta("album-entities-v1", favorites["albums"])
                try store.setMeta("album-copy-links-v1", favorites["recordAlbumIds"])
            }
            let order = snapshot.records.compactMap { row in
                row["listingOrder"].flatMap { place in row["id"]?.stringValue.map { JSONMember($0, place) } }
            }
            let last = snapshot.audit.compactMap { $0["id"]?.intValue }.max() ?? 0
            try store.setLocal("listing-seed", LocalRow(dictionaryLiteral: ("audit", .int(last)), ("order", .object(order))).json)
            try store.setLocal("base", LocalRow(dictionaryLiteral: ("origin", .string(origin)),
                ("marks", .object(marks.sorted { $0.key < $1.key }.map { JSONMember($0.key, .string($0.value)) }))).json)
        }
    }
}
