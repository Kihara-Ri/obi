// 作品下的待确认副本、手动关联和来源，对照 web/src/components/ArtistCatalog/WorkDetail.tsx。
import ObiArtist
import SwiftUI

struct ArtistWorkDetails: View {
    let page: ArtistPageState
    let work: ArtistWork
    let ownership: ArtistOwnership.Work
    let others: [ArtistCopy]
    @State private var linksOpen = false

    var body: some View {
        if !ownership.pending.isEmpty {
            pendingCopies.entryTransition()
        }
        if !ownership.copies.isEmpty {
            Text("我的副本").obiType(.body, .semibold).accessibilityAddTraits(.isHeader)
                .entryTransition()
            ForEach(ownership.copies) { item in
                linkedCopy(item).entryTransition()
                ArtistQueueRows(page: page, copy: item.copy)
                    .ledgerAnimation(value: page.visibleQueue)
            }
        }
        if ownership.copies.isEmpty && ownership.pending.isEmpty {
            Text("还没有这部作品的副本。").foregroundStyle(.secondary).entryTransition()
        }
        if !others.isEmpty {
            otherCopies.entryTransition()
        }
        if let url = work.sourceURL {
            Link(destination: url) {
                Label("在 MusicBrainz 打开这部作品", systemImage: "arrow.up.right")
            }
            .buttonStyle(.borderless).entryTransition()
        }
    }

    private var pendingCopies: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(ArtistPresentation.checkQuestion(title: work.title, count: ownership.pending.count),
                  systemImage: "questionmark.circle")
                .obiType(.body, .semibold).contentTransition(.opacity)
            ForEach(ownership.pending) { item in
                ArtistCopyRow(copy: item.copy, circulation: page.modules.circulation,
                              note: ArtistPresentation.checkReason(item), actionSpacing: 12) {
                    Button("是这张") { page.link(item.copy, to: work) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(!page.canEdit(item.copy))
                    Button("换一部作品") { page.pick(for: item.copy) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!page.canEdit(item.copy))
                }
                .entryTransition()
                ArtistQueueRows(page: page, copy: item.copy)
            }
        }
        .ledgerAnimation(value: ownership.pending)
        .ledgerAnimation(value: page.modules)
        .ledgerAnimation(value: page.saving)
        .ledgerAnimation(value: page.visibleQueue)
    }

    private func linkedCopy(_ item: ArtistOwnership.Linked) -> some View {
        NavigationLink(value: CopyLink(item.id)) {
            ArtistCopySummary(copy: item.copy, circulation: page.modules.circulation,
                              note: item.link.state == "release" ? "按发行版或条码对上" : "已手动确认")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .navigationLinkIndicatorVisibility(.visible)
        .swipeActions(allowsFullSwipe: false) {
            if item.link.state == "confirmed" { unlinkButton(item) }
        }
        .contextMenu {
            if item.link.state == "confirmed" { unlinkButton(item) }
        }
        .ledgerAnimation(value: page.modules)
    }

    private func unlinkButton(_ item: ArtistOwnership.Linked) -> some View {
        Button(role: .destructive) {
            page.unlink(item.copy, from: item.link)
        } label: {
            Label("取消关联", systemImage: "link")
        }
        .disabled(!page.canEdit(item.copy))
    }

    private var otherCopies: some View {
        DisclosureGroup("关联其他副本 · \(others.count)", isExpanded: $linksOpen) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(others) { copy in
                    ArtistCopyRow(copy: copy, circulation: page.modules.circulation) {
                        Button("关联到这部") { page.link(copy, to: work) }.disabled(!page.canEdit(copy))
                    }
                    .entryTransition()
                    ArtistQueueRows(page: page, copy: copy)
                }
            }
        }
        .ledgerAnimation(value: linksOpen)
        .ledgerAnimation(value: others)
        .ledgerAnimation(value: page.modules)
        .ledgerAnimation(value: page.saving)
        .ledgerAnimation(value: page.visibleQueue)
    }
}

struct ArtistUnlinked: View {
    let page: ArtistPageState
    let copies: [ArtistCopy]
    @State private var expanded = false

    var body: some View {
        if !copies.isEmpty {
            Section {
                DisclosureGroup("未关联的本地副本 · \(copies.count) 张", isExpanded: $expanded) {
                    ForEach(copies) { copy in
                        ArtistCopyRow(copy: copy, circulation: page.modules.circulation, showsEdition: false) {
                            RouteLink(value: CopyLink(copy.id)) { Text("详情") }
                            Button("选作品") { page.pick(for: copy) }
                                .disabled(!page.library.complete || !page.canEdit(copy))
                        }
                        .entryTransition()
                    }
                }
            }
            .entryTransition()
            .ledgerAnimation(value: expanded)
            .ledgerAnimation(value: copies)
            .ledgerAnimation(value: page.library.complete)
        }
    }
}

private struct ArtistCopyRow<Actions: View>: View {
    let copy: ArtistCopy
    let circulation: Bool
    var note: String?
    var showsEdition = true
    var actionSpacing: CGFloat?
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ArtistCopySummary(copy: copy, circulation: circulation, note: note, showsEdition: showsEdition)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: actionSpacing) { actions() }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading) { actions() }
            }
            .buttonStyle(.borderless)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(copy.title)
        }
    }
}

private struct ArtistCopySummary: View {
    let copy: ArtistCopy
    let circulation: Bool
    var note: String?
    var showsEdition = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(copy.title).obiType(.body, .semibold).contentTransition(.opacity)
            let metadata = ArtistPresentation.copyMetadata(copy, circulation: circulation, showsEdition: showsEdition)
            if !metadata.isEmpty {
                Text(metadata).obiType(.caption).foregroundStyle(.secondary).contentTransition(.opacity).entryTransition()
            }
            if let note {
                Text(note).obiType(.caption).foregroundStyle(.secondary).contentTransition(.opacity).entryTransition()
            }
        }
    }
}
