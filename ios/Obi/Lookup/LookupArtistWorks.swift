// 公开艺人作品的逐页读取与分类，对照 web/src/forms/ReserveArtistWorks.tsx。
import ObiCatalog
import SwiftUI

struct LookupArtistWorks<AlbumRows: View>: View {
    let artist: CatalogArtist
    let service: LookupService
    var onBack: (() -> Void)?
    @ViewBuilder let albumRows: ([CatalogAlbum]) -> AlbumRows

    @State private var works: [CatalogWork] = []
    @State private var picked: CatalogCategory?
    @State private var attempt = 0
    @State private var busy = true
    @State private var error: String?
    @State private var nextOffset: Int? = 0
    @State private var pages = 0

    private var category: CatalogCategory { picked ?? CatalogWorks.firstCategory(works) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let onBack {
                Button(action: onBack) { Text("‹ 其他结果").obiType(.filter).foregroundStyle(ObiInk.muted).frame(minHeight: 32) }
                    .buttonStyle(.plain).accessibilityLabel("其他结果")
            }
            HStack(spacing: 12) {
                LookupArtistMark(name: artist.name, side: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(artist.name).obiType(.input, .semibold).foregroundStyle(ObiInk.text)
                    if !artist.subtitle.isEmpty { Text(artist.subtitle).obiType(.caption).foregroundStyle(ObiInk.muted) }
                }
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            ObiCategoryBar(values: CatalogWorks.categories(works), selection: Binding(get: { category }, set: { picked = $0 }),
                           label: \.label) { value in
                "\(works.count { $0.category == value })\(busy ? "+" : "")"
            }
            .accessibilityElement(children: .contain).accessibilityLabel("作品分类")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Section {
            if let error {
                ObiBanner((works.isEmpty ? "" : "后面的作品没读完：") + error, tone: .error) { if !busy { attempt += 1 } }
                    .entryTransition()
            }
            let albums = works.filter { $0.category == category }.map { $0.album(artist: artist) }
            if !albums.isEmpty {
                albumRows(albums)
                    .id(category)
                    .entryTransition()
            } else if busy {
                ObiBanner("正在读取作品…", tone: .busy).entryTransition()
            } else if error == nil {
                ObiBanner("\(artist.name) 没有\(category.label)。").entryTransition()
            }
        }
        .task(id: attempt) { await loadPages() }
        .ledgerAnimation(value: works)
        .ledgerAnimation(value: category)
        .ledgerAnimation(value: error)
        .ledgerAnimation(value: busy)
        .sensoryFeedback(.error, trigger: error) { _, next in next != nil }
    }

    private func loadPages() async {
        guard nextOffset != nil, pages < CatalogWorksPage.maxPages else { return }
        busy = true
        error = nil
        defer { if !Task.isCancelled { busy = false } }
        do {
            while let offset = nextOffset, pages < CatalogWorksPage.maxPages {
                let page = try await service.artistWorks(artist, offset: offset)
                try Task.checkCancellation()
                works = CatalogWorks.sortedUnique(works + page.works)
                nextOffset = page.nextOffset
                pages += 1
            }
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
