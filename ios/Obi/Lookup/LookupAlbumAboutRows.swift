// 简介、风格、评分和代表版曲目，对照 web/src/forms/ReserveAlbumDetail.tsx。
import ObiCatalog
import ObiCore
import ObiEntry
import SwiftUI

struct LookupAlbumAboutRows: View {
    let album: CatalogAlbum
    let service: LookupService

    @State private var about: CatalogAbout?
    @State private var representatives: [ReleaseCandidate]?
    @State private var tracks: JSONValue?
    @State private var tracksError: String?
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let about {
                let genres = LookupGenres.labels(about.genres)
                if about.rating != nil || !genres.isEmpty {
                    ObiWrap(gap: 6, leading: true) {
                        if let rating = about.rating {
                            let value = rating.value.formatted(.number.precision(.fractionLength(1)))
                            chip("★ \(value) · \(rating.votes) 人")
                                .accessibilityLabel("MusicBrainz 评分 \(value)，\(rating.votes) 人")
                        }
                        ForEach(genres, id: \.self) { chip($0) }
                    }
                    .entryTransition()
                }
                if let intro = about.intro {
                    LookupAlbumIntro(text: intro.text).entryTransition()
                }
            }
            if let tracks {
                CopyTracklist(discs: ReleaseInfo(tracks).trackDiscs, reference: isDigitalReference(tracks))
                    .entryTransition()
            } else if let tracksError {
                ObiBanner(tracksError, tone: .error) { attempt += 1 }.entryTransition()
            } else if representatives?.isEmpty != true {
                ObiBanner("正在读取曲目…", tone: .busy).entryTransition()
            }
            HStack(spacing: 14) {
                if let url = album.sourceURL { entrySourceLink((album.sourceLabel, url)) }
                if let url = about?.intro?.url, url.scheme == "https" {
                    entrySourceLink(("维基百科", url)).entryTransition()
                }
            }
            .buttonStyle(.borderless).obiType(.filter).tint(ObiInk.muted)
        }
        .ledgerAnimation(value: about)
        .ledgerAnimation(value: tracks)
        .ledgerAnimation(value: representatives)
        .ledgerAnimation(value: tracksError)
        .sensoryFeedback(.error, trigger: tracksError) { _, next in next != nil }
        .task {
            guard about == nil, let found = try? await service.about(album), !Task.isCancelled else { return }
            about = found
        }
        .task(id: attempt) { await readTracks() }
    }

    private func chip(_ text: String) -> some View {
        Text(text).obiType(.caption).foregroundStyle(ObiInk.text).padding(.horizontal, 10).padding(.vertical, 4)
            .background(ObiInk.surface3, in: Capsule())
    }

    private func readTracks() async {
        guard tracks == nil else { return }
        tracksError = nil
        do {
            if representatives == nil {
                let versions = try await service.versions(album, medium: .auto)
                try Task.checkCancellation()
                representatives = versions
            }
            guard let candidate = LookupService.representative(representatives ?? []) else { return }
            let info = try await service.entry.releaseDetails(id: candidate.id)
            try Task.checkCancellation()
            tracks = info
        } catch {
            if !Task.isCancelled { tracksError = error.localizedDescription }
        }
    }
}

private struct LookupAlbumIntro: View {
    let text: String
    @State private var open = false
    @State private var fullHeight: CGFloat = 0
    @State private var fourLineHeight: CGFloat = 0

    private var hasOverflow: Bool { fourLineHeight > 0 && fullHeight > fourLineHeight }

    var body: some View {
        VStack(alignment: .leading) {
            Text(text)
                .lineLimit(open ? nil : 4).obiType(.control).lineSpacing(3).foregroundStyle(ObiInk.muted)
                .background { measuredText(lines: nil, height: $fullHeight) }
                .background { measuredText(lines: 4, height: $fourLineHeight) }
            if hasOverflow {
                Button(open ? "收起" : "展开") { open.toggle() }
                    .buttonStyle(.borderless).obiType(.filter, .semibold).tint(ObiInk.text)
                    .contentTransition(.opacity)
                    .entryTransition()
            }
        }
        .ledgerAnimation(value: open)
        .ledgerAnimation(value: hasOverflow)
    }

    private func measuredText(lines: Int?, height: Binding<CGFloat>) -> some View {
        Text(text).obiType(.control).lineSpacing(3).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
            .hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height.wrappedValue = $0 }
    }
}
