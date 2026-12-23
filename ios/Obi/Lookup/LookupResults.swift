// 精确结果与文字结果的区段，对照 web/src/pages/{LookupPage,LookupText,AlbumResults}.tsx。
import ObiCatalog
import ObiCore
import ObiEntry
import SwiftUI

struct LookupResultContext {
    let session: LookupSession
    let covers: CoverLoader?
    let medium: LookupMedium

    @MainActor var circulation: Bool { LedgerModules(session.ledger.snapshot).circulation }

    @MainActor func ownedNote(_ records: [Record]) -> String {
        LookupOwnership.note(records, circulation: circulation)
    }
}

struct LookupResults: View {
    let result: LookupResult
    let context: LookupResultContext
    let retry: () -> Void

    var body: some View {
        if let text = result.text {
            LookupTextResults(found: text, service: context.session.service, retry: retry) { albums in
                LookupAlbumResults(albums: albums, context: context)
            }
        } else {
            exactRows
        }
    }

    @ViewBuilder private var exactRows: some View {
        let matches = LookupOwnership.matching(context.session.records, query: result.query)
        let rows = matches.compactMap(ShelfEntry.init)
        if rows.isEmpty {
            Text("库里还没有这个\(result.query.itemLabel)").foregroundStyle(.secondary).entryTransition()
        } else {
            Section {
                ForEach(rows) { row in
                    NavigationLink(value: row.id) {
                        LookupCopySummary(record: row.record, covers: context.covers, session: context.session)
                    }
                    .entryTransition()
                }
            } header: {
                Text("库里已有 \(rows.count) 张").contentTransition(.numericText()).obiSectionTitle()
            }
            .entryTransition()
        }
        Section(title: LookupPresentation.exactTitle(result.candidates)) {
            if !result.note.isEmpty {
                Text(result.note + " 暂不可用，结果可能不全").foregroundStyle(.secondary)
            } else if result.candidates.isEmpty {
                Text("各资料库都没有这个\(result.query.itemLabel)；不会按标题猜测相似版本。")
                    .foregroundStyle(.secondary)
            }
            ForEach(result.candidates) { candidate in
                LookupCandidateRow(candidate: candidate, context: context, owned: context.ownedNote(matches))
                    .entryTransition()
            }
        }
        .entryTransition()
        .ledgerAnimation(value: rows)
    }
}

struct LookupTextResults<AlbumRows: View>: View {
    let found: CatalogTextResults
    let service: LookupService
    @ViewBuilder let albumRows: ([CatalogAlbum]) -> AlbumRows
    let retry: () -> Void
    @State private var artist: CatalogArtist?

    init(found: CatalogTextResults, service: LookupService, retry: @escaping () -> Void,
         @ViewBuilder albumRows: @escaping ([CatalogAlbum]) -> AlbumRows) {
        self.found = found
        self.service = service
        self.albumRows = albumRows
        self.retry = retry
        _artist = State(initialValue: found.exact)
    }

    var body: some View {
        Group {
            if let artist {
                LookupArtistWorks(artist: artist, service: service, onBack: found.canShowOtherResults ? { self.artist = nil } : nil,
                                  albumRows: albumRows)
                    .id(artist.id)
                    .entryTransition()
            } else {
                overview.entryTransition()
            }
        }
        .ledgerAnimation(value: artist)
    }

    @ViewBuilder private var overview: some View {
        if !found.note.isEmpty {
            Section {
                Text(found.note + "，结果可能不全").foregroundStyle(.secondary)
                Button("重试", action: retry)
            }
            .entryTransition()
        }
        if !found.artists.isEmpty {
            Section(title: "艺人") {
                ForEach(found.artists.prefix(LookupPresentation.initialArtistCount)) { person in
                    Button { artist = person } label: {
                        HStack {
                            Label {
                                VStack(alignment: .leading) {
                                    Text(person.name).foregroundStyle(.primary)
                                    Text(person.subtitle).obiType(.control).foregroundStyle(.secondary)
                                }
                            } icon: { Image(systemName: "person").accessibilityHidden(true) }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.forward").obiType(.caption).accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        if !found.albumsDown {
            let title = LookupPresentation.albumTitle(count: found.albums.count, hasArtists: !found.artists.isEmpty)
            if found.albums.isEmpty {
                Text(title).foregroundStyle(.secondary).entryTransition()
            } else {
                Section(title: title) { albumRows(found.albums) }
                    .entryTransition()
            }
        }
    }
}

struct LookupAlbumResults: View {
    let albums: [CatalogAlbum]
    let context: LookupResultContext

    var body: some View {
        let rows = LookupPresentation.rankAlbums(albums, records: context.session.records)
        ForEach(rows) { row in
            LookupAlbumRow(match: row, context: context)
                .entryTransition()
        }
        .ledgerAnimation(value: rows)
    }
}
