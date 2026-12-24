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
            Text("库里还没有这个\(result.query.itemLabel)").obiType(.control).foregroundStyle(ObiInk.muted).entryTransition()
        } else {
            Section {
                ForEach(rows) { row in
                    RouteLink(value: row.id) {
                        LookupCopySummary(record: row.record, covers: context.covers, session: context.session)
                    }
                    .buttonStyle(.plain).entryTransition()
                }
            } header: {
                LookupHeading("库里已有 \(rows.count) 张")
            }
            .entryTransition()
        }
        Section {
            if !result.note.isEmpty {
                ObiBanner(result.note + " 暂不可用，结果可能不全", tone: .warning, action: retry)
            } else if result.candidates.isEmpty {
                ObiBanner("各资料库都没有这个\(result.query.itemLabel)；不会按标题猜测相似版本。")
            }
            ForEach(result.candidates) { candidate in
                LookupCandidateRow(candidate: candidate, context: context, owned: context.ownedNote(matches))
                    .entryTransition()
            }
        } header: {
            LookupHeading(LookupPresentation.exactTitle(result.candidates)).padding(.top, 8)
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
            ObiBanner(found.note + "，结果可能不全", tone: .warning, action: retry).entryTransition()
        }
        if !found.artists.isEmpty {
            Section {
                VStack(spacing: 0) {
                    ForEach(found.artists.prefix(LookupPresentation.initialArtistCount)) { person in
                        Button { artist = person } label: { LookupArtistLine(artist: person) }.buttonStyle(.plain)
                    }
                }
            } header: { LookupHeading("艺人") }
        }
        if !found.albumsDown {
            let title = LookupPresentation.albumTitle(count: found.albums.count, hasArtists: !found.artists.isEmpty)
            if found.albums.isEmpty {
                ObiBanner(title).entryTransition()
            } else {
                Section { albumRows(found.albums) } header: { LookupHeading(title).padding(.top, 8) }
                    .entryTransition()
            }
        }
    }
}

/// 艺人结果的一行：圆形首字、名字与说明。
private struct LookupArtistLine: View {
    let artist: CatalogArtist

    var body: some View {
        HStack(spacing: 12) {
            LookupArtistMark(name: artist.name, side: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(artist.name).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                if !artist.subtitle.isEmpty { Text(artist.subtitle).obiType(.caption).foregroundStyle(ObiInk.muted) }
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.forward").obiType(.caption, .semibold).foregroundStyle(ObiInk.faint).accessibilityHidden(true)
        }
        .padding(.vertical, 8).frame(minHeight: 60).contentShape(.rect)
        .overlay(alignment: .top) { ObiInk.line.frame(height: 1) }
    }
}

struct LookupArtistMark: View {
    let name: String
    let side: CGFloat

    var body: some View {
        Text(String(name.prefix(1))).obiType(.page, .semibold).foregroundStyle(ObiInk.muted)
            .frame(width: side, height: side).background(ObiInk.surface3, in: Circle()).accessibilityHidden(true)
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
