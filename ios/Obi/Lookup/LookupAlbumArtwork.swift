// 公开艺人作品的同源封面与 CAA 回退，对照 web/src/forms/ReserveArtistWorks.tsx、pages/AlbumResults.tsx。
import ObiCatalog
import ObiSync
import SwiftUI
import UIKit

struct LookupAlbumArtwork: View {
    let album: CatalogAlbum
    let model: LedgerModel
    var side: CGFloat = 44
    var body: some View {
        let caa = side > 250 ? album.caaURL?.deletingLastPathComponent().appending(path: "front-500") : album.caaURL
        CachedArtwork(source: album.cover, fallback: caa?.absoluteString, side: side)
    }
}

struct LookupThumbnailFallback: View {
    let primary: URL?
    let fallback: URL?
    var side: CGFloat = 44

    var body: some View {
        CachedArtwork(source: primary?.absoluteString ?? "", fallback: fallback?.absoluteString, side: side)
    }
}
