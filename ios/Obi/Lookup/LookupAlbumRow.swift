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
        VStack(alignment: .leading, spacing: 0) {
            header
            ObiReveal(open: open) {
                VStack(alignment: .leading, spacing: 12) {
                    if !confirming && album.supportsAbout {
                        LookupAlbumAboutRows(album: album, service: context.session.service)
                            .padding(.leading, typeSize.isAccessibilitySize ? 0 : 66)
                            .entryTransition()
                    }
                    if requestedVersions || confirming {
                        LookupAlbumVersions(match: match, context: context, versions: $versions, more: $moreVersions)
                            .entryTransition()
                    } else {
                        Button { requestedVersions = true } label: {
                            Text("看版本、以此入库").obiType(.control, .semibold).foregroundStyle(ObiInk.text)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(ObiInk.surface3, in: .rect(cornerRadius: 10)).contentShape(.rect)
                        }
                        .buttonStyle(.plain).entryTransition()
                    }
                }
                .padding(.top, 12)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10).obiPanel(14, fill: ObiInk.track)
        .ledgerAnimation(value: open)
        .ledgerAnimation(value: requestedVersions)
        .ledgerAnimation(value: confirming)
        .ledgerAnimation(value: match)
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button { ObiHaptics.tick(); open.toggle() } label: {
                HStack(spacing: 14) {
                    LookupAlbumArtwork(album: album, model: context.session.ledger, side: 52)
                        .modifier(ShelfCoverSource(id: match.copies.first?.id, place: place))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(album.title).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                        Text(album.artist).obiType(.caption, .medium).foregroundStyle(ObiInk.text)
                        Text([album.year, album.kindLabel, album.sourceLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                            .obiType(.caption).foregroundStyle(ObiInk.muted)
                    }
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    if match.copies.isEmpty { ObiFoldMark(open: open) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "已展开" : "已收起")
            if let copy = match.copies.first, let id = copy.id {
                CopyRouteLink(copy: CopyLink(id), cover: copy.cover, place: place) {
                    Text("库里已有").obiType(.detail, .semibold).foregroundStyle(ObiInk.link)
                        .padding(.horizontal, 10).padding(.vertical, 5).overlay { Capsule().strokeBorder(ObiInk.link) }
                        .fixedSize().frame(minHeight: 44).contentShape(.rect)
                }
                    .buttonStyle(.plain)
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
        VStack(alignment: .leading, spacing: 8) {
            if let error {
                ObiBanner(error, tone: .error) { self.error = nil }.entryTransition()
            } else if let versions {
                if versions.isEmpty {
                    ObiBanner("没有找到匹配的版本").entryTransition()
                } else {
                    versionRows(versions)
                }
            } else {
                ObiBanner("读取版本中…", tone: .busy).entryTransition().task { await loadVersions() }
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
            Button { more = true } label: {
                Text(LookupPresentation.moreVersions(rows.count - initialCount)).obiType(.caption).underline()
                    .foregroundStyle(ObiInk.muted).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
                .accessibilityHint("展开剩余版本")
                .buttonStyle(.plain)
                .entryTransition()
        }
    }
}
