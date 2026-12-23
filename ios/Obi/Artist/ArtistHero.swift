// 收藏封面、艺人概况、别名和缓存资料，对照 web/src/components/ArtistHero/{ArtistHero,ArtistSource}.tsx。
import ObiArtist
import SwiftUI

struct ArtistHero: View {
    let page: ArtistPageState
    let collection: ArtistCollection
    @State private var aliasesOpen = false

    var body: some View {
        let response = page.library.profile
        let profile = response?.profile
        let name = profile?.name?.whenFilled ?? page.library.name
        Section {
            VStack(alignment: .leading, spacing: 8) {
                ArtistPortrait(name: name, paths: collection.coverPaths, page: page)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
                Text(name).obiType(.amount, .bold).contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
                if let profile {
                    let synopsis = ArtistPresentation.synopsis(profile)
                    if !synopsis.isEmpty {
                        Text(synopsis).foregroundStyle(.secondary).contentTransition(.opacity).entryTransition()
                    }
                    if let note = profile.abbreviation?.whenFilled {
                        Text(note).contentTransition(.opacity).entryTransition()
                    }
                }
                let note = ArtistPresentation.identityNote(local: page.library.name, profile: response)
                if !note.isEmpty { Text(note).obiType(.control).contentTransition(.opacity).entryTransition() }
                if let url = profile?.sourceURL {
                    Link(destination: url) { Label("MusicBrainz", systemImage: "arrow.up.right") }
                        .buttonStyle(.borderless).entryTransition()
                }
            }
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            HStack(alignment: .top, spacing: 8) {
                statistic("持有", count: collection.holding)
                if page.modules.trading {
                    statistic("售出中", count: collection.shipping).entryTransition()
                    statistic("曾收藏", count: collection.sold).entryTransition()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("我的收藏")
            .ledgerAnimation(value: page.modules.trading)
            .ledgerAnimation(value: [collection.holding, collection.shipping, collection.sold])
            if let profile, !profile.genres.isEmpty {
                ArtistGenreTags(genres: profile.genres).entryTransition()
            }
            if let profile, !profile.aliases.isEmpty {
                DisclosureGroup("别名 \(profile.aliases.count)", isExpanded: $aliasesOpen) {
                    Text(profile.aliases.joined(separator: "、")).foregroundStyle(.secondary)
                        .contentTransition(.opacity).entryTransition()
                }
                .ledgerAnimation(value: aliasesOpen).entryTransition()
            }
        }
    }

    private func statistic(_ label: String, count: Int) -> some View {
        VStack(spacing: 4) {
            Text(count, format: .number).obiType(.page, .semibold)
                .monospacedDigit().contentTransition(.numericText())
            Text(label).obiType(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(count.formatted())
    }
}

private struct ArtistGenreTags: View {
    let genres: [String]
    @State private var expanded = false

    var body: some View {
        let shown = ArtistPresentation.visibleGenres(genres, expanded: expanded)
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, genre in
                        Text(genre).obiType(.caption)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.quaternary, in: Capsule())
                            .fixedSize().contentTransition(.opacity).entryTransition()
                    }
                }
            }
            .scrollIndicators(.hidden)
            if genres.count > 6 {
                Button(expanded ? "收起" : "展开全部") { expanded.toggle() }
                    .obiType(.caption).buttonStyle(.borderless).contentTransition(.opacity)
                    .accessibilityValue(expanded ? "已展开" : "已收起")
                    .entryTransition()
            }
        }
        .ledgerAnimation(value: shown)
        .ledgerAnimation(value: expanded)
    }
}

private struct ArtistPortrait: View {
    let name: String
    let paths: [String]
    let page: ArtistPageState
    @State private var failed: Set<String> = []

    var body: some View {
        let available = paths.filter { !failed.contains($0) }
        let shown = available.count >= 4 ? Array(available.prefix(4)) : Array(available.prefix(1))
        RoundedRectangle(cornerRadius: 16).fill(.quaternary).overlay {
            if shown.isEmpty {
                Text(String(name.prefix(1))).obiType(.amount, .bold).entryTransition()
            } else if shown.count == 4 {
                LazyVGrid(columns: [GridItem(.fixed(48), spacing: 0), GridItem(.fixed(48), spacing: 0)], spacing: 0) {
                    ForEach(shown, id: \.self) { image($0, side: 48) }
                }
                .entryTransition()
            } else if let path = shown.first {
                image(path, side: 96).id(path).entryTransition()
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(.rect(cornerRadius: 16))
        .ledgerAnimation(value: shown)
        .onChange(of: page.refreshRequest) { _, _ in failed = [] }
    }

    private func image(_ path: String, side: CGFloat) -> some View {
        ArtistArtworkView(title: name, localPath: path, remotePath: nil, page: page, side: side) {
            failed.insert(path)
        }
    }
}

struct ArtistSourceSection: View {
    let page: ArtistPageState
    let changeArtist: () -> Void
    let searchArtist: () -> Void

    var body: some View {
        let library = page.library
        Section(title: "来源与资料管理") {
            Text(ArtistPresentation.source(library.profile?.source)).contentTransition(.opacity)
            if let source = library.catalogSource, source.fetchedAt != nil {
                LabeledContent("作品目录", value: ArtistPresentation.source(source))
                    .contentTransition(.opacity).entryTransition()
            }
            if let error = library.profile?.source.error, library.profile?.identityInvalid == false {
                Label(error, systemImage: "exclamationmark.circle").contentTransition(.opacity).entryTransition()
            }
            if library.profile?.isBound == true {
                Button("更新资料", action: page.refresh)
                    .disabled(library.profileLoading || library.progress != nil || page.bindingBusy)
                Button("更换艺人", action: changeArtist)
                    .disabled(!page.canManageIdentity)
                Button("调整资料搜索名称", action: searchArtist)
                    .disabled(!page.canManageIdentity)
            }
        }
        .ledgerAnimation(value: library.catalogSource)
        .ledgerAnimation(value: library.profile)
    }
}
