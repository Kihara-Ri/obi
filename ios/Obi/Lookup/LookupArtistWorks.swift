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
        Section {
            if let onBack { Button("其他结果", systemImage: "chevron.backward", action: onBack) }
            Label {
                VStack(alignment: .leading) {
                    Text(artist.name).obiType(.body, .semibold)
                    Text(artist.subtitle).obiType(.control).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "person").accessibilityHidden(true) }
            Picker("作品分类", selection: Binding(get: { category }, set: { picked = $0 })) {
                ForEach(CatalogWorks.categories(works), id: \.self) { value in
                    Text("\(value.label) \(works.count { $0.category == value })\(busy ? "+" : "")")
                        .tag(value)
                }
            }
            .obiMenuRow("作品分类")
            .contentTransition(.opacity)
        }
        Section {
            if let error {
                Text((works.isEmpty ? "" : "后面的作品没读完：") + error).entryTransition()
                Button("重试") { attempt += 1 }.disabled(busy)
            }
            let albums = works.filter { $0.category == category }.map { $0.album(artist: artist) }
            if !albums.isEmpty {
                albumRows(albums)
                    .id(category)
                    .entryTransition()
            } else if busy {
                ProgressView("正在读取作品…").entryTransition()
            } else if error == nil {
                Text("\(artist.name) 没有\(category.label)。").entryTransition().foregroundStyle(.secondary)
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
