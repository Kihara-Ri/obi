// 专辑展开、同名副本和发行版分页显示，对照 web/src/pages/AlbumResults.tsx。
import ObiCatalog
import ObiEntry
import SwiftUI

struct LookupAlbumRow: View {
    let match: LookupAlbumMatch
    let context: LookupResultContext
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var open = false
    @State private var requestedVersions = false
    @State private var versions: [ReleaseCandidate]?
    @State private var moreVersions = false
    @State private var place = UUID().uuidString

    private var album: CatalogAlbum { match.album }
    private var confirming: Bool { context.session.target != nil }

    var body: some View {
        Group {
            header
            if open {
                Group {
                    if !confirming && album.supportsAbout {
                        LookupAlbumAboutRows(album: album, service: context.session.service)
                            .entryTransition()
                    }
                    if requestedVersions || confirming {
                        LookupAlbumVersions(match: match, context: context, versions: $versions, more: $moreVersions)
                            .entryTransition()
                    } else {
                        Button("看版本、以此入库") { requestedVersions = true }
                            .buttonStyle(.borderless)
                            .entryTransition()
                    }
                }
                .entryTransition()
            }
        }
        .ledgerAnimation(value: open)
        .ledgerAnimation(value: requestedVersions)
        .ledgerAnimation(value: confirming)
        .ledgerAnimation(value: match)
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            Button { open.toggle() } label: {
                HStack(alignment: .top) {
                    LookupAlbumArtwork(album: album, model: context.session.ledger)
                        .modifier(ShelfCoverSource(id: match.copies.first?.id, place: place))
                    VStack(alignment: .leading) {
                        Text(album.title).obiType(.body, .semibold).foregroundStyle(.primary)
                        Text(album.artist).foregroundStyle(.secondary)
                        Text([album.year, album.kindLabel, album.sourceLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                            .obiType(.control).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: open ? "chevron.down" : "chevron.forward")
                        .obiType(.caption).accessibilityHidden(true).contentTransition(.opacity)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityValue(open ? "已展开" : "已收起")
            if let copy = match.copies.first, let id = copy.id {
                CopyRouteLink(copy: CopyLink(id), cover: copy.cover, place: place) { Text("库里已有") }
                    .obiType(.caption, .semibold)
                    .buttonStyle(.borderless)
                    .entryTransition()
            }
        }
        .ledgerAnimation(value: typeSize)
    }

}

private struct LookupAlbumVersions: View {
    let match: LookupAlbumMatch
    let context: LookupResultContext

    @Binding var versions: [ReleaseCandidate]?
    @Binding var more: Bool
    @State private var error: String?

    var body: some View {
        Group {
            if let error {
                Text(error).entryTransition()
                Button("重试") { self.error = nil }.buttonStyle(.borderless).entryTransition()
            } else if let versions {
                if versions.isEmpty {
                    Text("没有找到匹配的版本").foregroundStyle(.secondary).entryTransition()
                } else {
                    versionRows(versions)
                }
            } else {
                ProgressView("读取版本中…").entryTransition().task { await loadVersions() }
            }
        }
        .ledgerAnimation(value: versions)
        .ledgerAnimation(value: error)
        .ledgerAnimation(value: more)
        .sensoryFeedback(.error, trigger: error) { _, next in next != nil }
    }

    private func loadVersions() async {
        do {
            let values = try await context.session.service.versions(match.album, medium: context.medium)
            try Task.checkCancellation()
            versions = values
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    @ViewBuilder private func versionRows(_ versions: [ReleaseCandidate]) -> some View {
        let rows = LookupPresentation.rankVersions(versions, owned: match.copies)
        let initialCount = LookupPresentation.initialVersionCount
        ForEach(rows.prefix(more ? rows.count : initialCount)) { row in
            LookupCandidateRow(candidate: row.release, context: context, owned: context.ownedNote(match.copies),
                               tag: row.owned ? "库里这张" : nil, album: match.album)
                .entryTransition()
        }
        if !more && rows.count > initialCount {
            Button(LookupPresentation.moreVersions(rows.count - initialCount)) { more = true }
                .accessibilityHint("展开剩余版本")
                .buttonStyle(.borderless)
                .entryTransition()
        }
    }
}
