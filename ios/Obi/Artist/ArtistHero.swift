// 艺人页头部：左侧头像、名字与摘要，右上「⋯」展开来源管理，下面是收藏数字和风格标签。
// 对照 web/src/components/ArtistHero/ArtistHero.tsx。
import ObiArtist
import SwiftUI

struct ArtistHero: View {
    let page: ArtistPageState
    let collection: ArtistCollection
    let changeArtist: () -> Void
    let searchArtist: (String) -> Void
    @State private var aliasesOpen = false
    @State private var sourceOpen = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let response = page.library.profile
        let profile = response?.profile
        VStack(alignment: .leading, spacing: 16) {
            top(profile)
            if sourceOpen {
                ArtistSourcePanel(page: page, changeArtist: changeArtist, searchArtist: searchArtist).entryTransition()
            }
            origin(profile, note: ArtistPresentation.identityNote(local: page.library.name, profile: response))
            statistics
            tags(profile)
            if aliasesOpen, let aliases = profile?.aliases, !aliases.isEmpty {
                Text(aliases.joined(separator: "、")).obiType(.control).lineSpacing(4).foregroundStyle(ObiInk.muted)
                    .fixedSize(horizontal: false, vertical: true).entryTransition()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .ledgerAnimation(value: aliasesOpen)
        .ledgerAnimation(value: sourceOpen)
        .ledgerAnimation(value: typeSize)
    }

    private func top(_ profile: ArtistProfile?) -> some View {
        let name = profile?.name?.whenFilled ?? page.library.name
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        return HStack(alignment: .top, spacing: 6) {
            layout {
                ArtistPortrait(name: name, paths: collection.coverPaths, page: page).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).webSize(26, .bold).foregroundStyle(ObiInk.text).contentTransition(.opacity)
                        .accessibilityAddTraits(.isHeader)
                    if let synopsis = profile.map(ArtistPresentation.synopsis)?.whenFilled {
                        Text(synopsis).obiType(.body).foregroundStyle(ObiInk.muted).contentTransition(.opacity).entryTransition()
                    }
                    if let note = profile?.abbreviation?.whenFilled {
                        Text(note).obiType(.caption).foregroundStyle(ObiInk.faint).contentTransition(.opacity).entryTransition()
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { ObiHaptics.tick(); sourceOpen.toggle() } label: {
                Image(systemName: "ellipsis").obiType(.page, .semibold)
                    .foregroundStyle(sourceOpen ? ObiInk.text : ObiInk.muted)
                    .frame(width: 44, height: 44)
                    .background(sourceOpen ? ObiInk.track : .clear, in: Circle()).contentShape(Circle())
            }
            .buttonStyle(.plain).padding(.top, -6).padding(.trailing, -10)
            .accessibilityLabel("来源与资料管理").accessibilityValue(sourceOpen ? "已展开" : "已收起")
        }
    }

    /// 署名说明和资料来源写成一行，来源是链接。
    @ViewBuilder private func origin(_ profile: ArtistProfile?, note: String) -> some View {
        let link = profile?.sourceURL.map { url in
            var text = AttributedString("MusicBrainz ↗")
            text.link = url
            return text
        }
        let line = [note.whenFilled.map { AttributedString($0) }, link].compactMap { $0 }
        if let first = line.first {
            Text(line.dropFirst().reduce(first) { $0 + AttributedString(" · ") + $1 })
                .obiType(.caption).foregroundStyle(ObiInk.muted).tint(ObiInk.link)
                .contentTransition(.opacity).padding(.top, -4).entryTransition()
        }
    }

    private var statistics: some View {
        HStack(spacing: 0) {
            statistic("持有", count: collection.holding)
            if page.modules.trading {
                ObiInk.line.frame(width: 1).entryTransition()
                statistic("售出中", count: collection.shipping).entryTransition()
                ObiInk.line.frame(width: 1).entryTransition()
                statistic("曾收藏", count: collection.sold).entryTransition()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(ObiInk.track, in: .rect(cornerRadius: WebMetric.summaryRadius))
        .accessibilityElement(children: .contain).accessibilityLabel("我的收藏")
        .ledgerAnimation(value: page.modules.trading)
        .ledgerAnimation(value: [collection.holding, collection.shipping, collection.sold])
    }

    private func statistic(_ label: String, count: Int) -> some View {
        VStack(spacing: 4) {
            Text(count, format: .number).webSize(24, .bold).monospacedDigit()
                .foregroundStyle(count == 0 ? ObiInk.faint : ObiInk.text).contentTransition(.numericText())
            Text(label).obiType(.caption).foregroundStyle(ObiInk.muted)
        }
        .padding(.horizontal, 6).padding(.vertical, 14).frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityValue(count.formatted())
    }

    @ViewBuilder private func tags(_ profile: ArtistProfile?) -> some View {
        if let profile, !(profile.genres.isEmpty && profile.aliases.isEmpty) {
            ObiWrap(gap: 8, leading: true) {
                ForEach(Array(profile.genres.enumerated()), id: \.offset) { _, genre in
                    tag(genre).background(ObiInk.track, in: Capsule()).overlay { Capsule().strokeBorder(ObiInk.line) }
                        .foregroundStyle(ObiInk.text)
                }
                if !profile.aliases.isEmpty {
                    Button { ObiHaptics.tick(); aliasesOpen.toggle() } label: {
                        tag("别名 \(profile.aliases.count)").foregroundStyle(aliasesOpen ? ObiInk.text : ObiInk.muted)
                            .overlay { Capsule().strokeBorder(ObiInk.strongLine, style: .init(dash: aliasesOpen ? [] : [3])) }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain).accessibilityValue(aliasesOpen ? "已展开" : "已收起")
                }
            }
            .entryTransition()
        }
    }

    private func tag(_ text: String) -> some View {
        Text(text).obiType(.control).padding(.horizontal, 12).frame(minHeight: 36)
    }
}

/// 四张以上封面拼成方块，不足时用第一张，没有封面显示首字。
private struct ArtistPortrait: View {
    let name: String
    let paths: [String]
    let page: ArtistPageState
    @State private var failed: Set<String> = []

    var body: some View {
        let available = paths.filter { !failed.contains($0) }
        let shown = available.count >= 4 ? Array(available.prefix(4)) : Array(available.prefix(1))
        ZStack {
            (shown.count == 4 ? ObiInk.line : ObiInk.surface3)
            if shown.isEmpty {
                Text(String(name.prefix(1))).webSize(34, .semibold).foregroundStyle(ObiInk.muted).entryTransition()
            } else if shown.count == 4 {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(41), spacing: 2), count: 2), spacing: 2) {
                    ForEach(shown, id: \.self) { image($0, side: 41) }
                }
                .entryTransition()
            } else if let path = shown.first {
                image(path, side: 84).id(path).entryTransition()
            }
        }
        .frame(width: 84, height: 84).clipShape(.rect(cornerRadius: 18))
        .ledgerAnimation(value: shown)
        .onChange(of: page.refreshRequest) { _, _ in failed = [] }
    }

    private func image(_ path: String, side: CGFloat) -> some View {
        ArtistArtworkView(title: name, localPath: path, remotePath: nil, page: page, side: side, radius: 0) {
            failed.insert(path)
        }
    }
}
