// 公开艺人作品的同源封面与 CAA 回退，对照 web/src/forms/ReserveArtistWorks.tsx、pages/AlbumResults.tsx。
import ObiCatalog
import ObiSync
import SwiftUI
import UIKit

struct LookupAlbumArtwork: View {
    let album: CatalogAlbum
    let model: LedgerModel
    @State private var image: UIImage?
    @State private var proxyFinished = false

    var body: some View {
        let path = CatalogArtwork.path(workID: album.id)
        let usesProxy = path == album.cover
        let external = usesProxy ? album.caaURL : publicURL(album.cover)
        let fallback = external == album.caaURL ? nil : album.caaURL
        Group {
            if usesProxy, let image {
                Image(uiImage: image)
                    .resizable().scaledToFit()
                    .frame(width: 44, height: 44)
                    .clipShape(.rect(cornerRadius: 8))
                    .entryTransition()
            } else if usesProxy && !proxyFinished {
                EntryThumbnail(url: nil, side: 44).entryTransition()
            } else if fallback == nil {
                EntryThumbnail(url: external, side: 44).entryTransition()
            } else {
                LookupThumbnailFallback(primary: external, fallback: fallback)
            }
        }
        .accessibilityHidden(true)
        .ledgerAnimation(value: image != nil)
        .ledgerAnimation(value: proxyFinished)
        .task(id: model.apiClient.map(ObjectIdentifier.init)) {
            guard usesProxy, let path else { return }
            image = nil
            proxyFinished = false
            defer { if !Task.isCancelled { proxyFinished = true } }
            if let client = model.apiClient, let result = try? await client.get(path), !Task.isCancelled,
               result.header("Content-Type")?.hasPrefix("image/") == true {
                image = UIImage(data: result.body)
            }
        }
    }

    private func publicURL(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
}

struct LookupThumbnailFallback: View {
    let primary: URL?
    let fallback: URL?

    var body: some View {
        if let primary {
            AsyncImage(url: primary, transaction: .init(animation: LedgerMotion.fade)) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFit().frame(width: 44, height: 44)
                        .clipShape(.rect(cornerRadius: 8)).transition(.opacity)
                case .failure:
                    EntryThumbnail(url: fallback, side: 44).transition(.opacity)
                default:
                    EntryThumbnail(url: nil, side: 44)
                }
            }
        } else { EntryThumbnail(url: fallback, side: 44) }
    }
}
