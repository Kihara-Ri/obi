// 想要与委托共用目录草稿及提交顺序，对照 web/src/forms/{ReserveAlbumSearch,ReserveAlbums}.tsx。
import ObiCatalog
import ObiReserve

struct ReserveCatalogPick: Identifiable, Equatable, ReserveArtistEntry {
    let album: CatalogAlbum
    var deposit = ""

    static func key(_ album: CatalogAlbum) -> String { "\(album.source):\(album.id)" }

    var id: String { Self.key(album) }
    var artist: String { album.artist }

    var input: ReserveAlbumInput {
        var value = ReserveAlbumInput()
        value.title = album.title
        value.artist = artist
        value.albumID = album.id
        value.source = album.source
        value.year = album.year
        // 艺人作品的代理地址只在当前服务器有效。网页同样只保存公开封面地址。
        value.cover = album.cover == CatalogArtwork.path(workID: album.id) ? "" : album.cover
        value.deposit = deposit
        return value
    }
}

struct ReserveCatalogSelection: Equatable {
    private(set) var picks: [ReserveCatalogPick] = []

    func contains(_ album: CatalogAlbum) -> Bool { picks.contains { $0.id == ReserveCatalogPick.key(album) } }

    mutating func toggle(_ album: CatalogAlbum) {
        if let index = picks.firstIndex(where: { $0.id == ReserveCatalogPick.key(album) }) {
            picks.remove(at: index)
        } else {
            picks.append(ReserveCatalogPick(album: album))
        }
    }

    mutating func updateDeposit(_ deposit: String, for id: String) {
        guard let index = picks.firstIndex(where: { $0.id == id }) else { return }
        picks[index].deposit = deposit
    }

    func inputs(manual: [ReserveAlbumInput]) -> [ReserveAlbumInput] {
        picks.map(\.input) + manual.filter(\.hasName)
    }
}
