// 点开作品后的内容：待确认副本、我的副本、关联其他副本和来源。对照 web/src/components/ArtistCatalog/WorkDetail.tsx。
import ObiArtist
import SwiftUI

struct ArtistWorkDetails: View {
    let page: ArtistPageState
    let work: ArtistWork
    let ownership: ArtistOwnership.Work
    let others: [ArtistCopy]
    @State private var linksOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !ownership.pending.isEmpty { pendingCopies.entryTransition() }
            if !ownership.copies.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(ownership.copies) { linkedCopy($0).entryTransition() }
                }
                .accessibilityElement(children: .contain).accessibilityLabel("我的副本").entryTransition()
            }
            if ownership.copies.isEmpty && ownership.pending.isEmpty {
                Text("还没有这部作品的副本。").obiType(.caption).foregroundStyle(ObiInk.muted).entryTransition()
            }
            if !others.isEmpty { otherCopies.entryTransition() }
            if let url = work.sourceURL {
                Link("在 MusicBrainz 打开这部作品 ↗", destination: url)
                    .obiType(.caption).foregroundStyle(ObiInk.link).entryTransition()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .ledgerAnimation(value: linksOpen)
        .ledgerAnimation(value: ownership)
        .ledgerAnimation(value: others)
        .ledgerAnimation(value: page.modules)
        .ledgerAnimation(value: page.saving)
        .ledgerAnimation(value: page.visibleQueue)
    }

    private var pendingCopies: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "questionmark").obiType(.caption, .bold).accessibilityHidden(true)
                Text(ArtistPresentation.checkQuestion(title: work.title, count: ownership.pending.count))
                    .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
            }
            .obiType(.body, .semibold).foregroundStyle(ObiInk.text).accessibilityAddTraits(.isHeader)
            ForEach(ownership.pending) { item in
                ArtistCopyRow(page: page, copy: item.copy, note: ArtistPresentation.checkReason(item), fill: ObiInk.panel) {
                    Button { page.link(item.copy, to: work) } label: { Label("是这张", systemImage: "checkmark") }
                        .buttonStyle(ObiActionStyle(primary: true)).disabled(!page.canEdit(item.copy))
                    Button("换一部作品") { page.pick(for: item.copy) }
                        .buttonStyle(ObiActionStyle(primary: false, quiet: true)).disabled(!page.canEdit(item.copy))
                }
                .entryTransition()
            }
        }
        .padding(12).background(ObiInk.wash, in: .rect(cornerRadius: WebMetric.smallRadius))
        .overlay {
            RoundedRectangle(cornerRadius: WebMetric.smallRadius)
                .strokeBorder(ObiInk.link, style: .init(lineWidth: 1.5, dash: [4, 3]))
        }
    }

    private func linkedCopy(_ item: ArtistOwnership.Linked) -> some View {
        let confirmed = item.link.state == "confirmed"
        return ArtistCopyRow(page: page, copy: item.copy,
                             note: item.link.state == "release" ? "按发行版或条码对上" : "已手动确认") {
            RouteLink(value: CopyLink(item.id)) { Text("详情") }.accessibilityLabel("查看《\(item.copy.title)》详情")
            if confirmed {
                Button("取消关联") { page.unlink(item.copy, from: item.link) }
                    .buttonStyle(ObiActionStyle(primary: false, quiet: true)).disabled(!page.canEdit(item.copy))
            }
        }
    }

    private var otherCopies: some View {
        ObiFold(open: $linksOpen, gap: 8) {
            Text("关联其他副本 · \(others.count)").obiType(.control, .medium).foregroundStyle(ObiInk.muted)
                .contentTransition(.numericText()).frame(minHeight: 44)
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(others) { copy in
                    ArtistCopyRow(page: page, copy: copy) {
                        Button("关联到这部") { page.link(copy, to: work) }.disabled(!page.canEdit(copy))
                    }
                    .entryTransition()
                }
            }
        }
    }
}

struct ArtistUnlinked: View {
    let page: ArtistPageState
    let copies: [ArtistCopy]
    @State private var expanded = false

    var body: some View {
        if !copies.isEmpty {
            ObiFold(open: $expanded, gap: 8) {
                Text("未关联的本地副本 · \(copies.count) 张").obiType(.control, .medium).foregroundStyle(ObiInk.text)
                    .contentTransition(.numericText()).frame(minHeight: 44)
            } content: {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(copies) { copy in
                        ArtistCopyRow(page: page, copy: copy, showsEdition: false) {
                            RouteLink(value: CopyLink(copy.id)) { Text("详情") }
                            Button("选作品") { page.pick(for: copy) }
                                .disabled(!page.library.complete || !page.canEdit(copy))
                        }
                        .entryTransition()
                    }
                }
            }
            .entryTransition()
            .ledgerAnimation(value: copies)
            .ledgerAnimation(value: page.library.complete)
        }
    }
}

/// 一张副本：名称和说明在左，操作在右，放不下时操作换到下一行。
private struct ArtistCopyRow<Actions: View>: View {
    let page: ArtistPageState
    let copy: ArtistCopy
    var note: String?
    var showsEdition = true
    var fill = ObiInk.track
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { summary; Spacer(minLength: 0); buttons }
                VStack(alignment: .leading, spacing: 10) { summary; buttons }
            }
            ArtistQueueRows(page: page, copy: copy)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .contain).accessibilityLabel(copy.title)
        .ledgerAnimation(value: page.visibleQueue)
    }

    private var buttons: some View {
        FitRow(gap: 6, lineGap: 6) { actions() }.buttonStyle(ObiActionStyle(primary: false))
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(copy.title).obiType(.caption, .bold).foregroundStyle(ObiInk.text)
            let metadata = ArtistPresentation.copyMetadata(copy, circulation: page.modules.circulation, showsEdition: showsEdition)
            if !metadata.isEmpty {
                Text(metadata).obiType(.detail).foregroundStyle(ObiInk.muted).entryTransition()
            }
            if let note { Text(note).obiType(.detail).foregroundStyle(ObiInk.faint).entryTransition() }
        }
        .contentTransition(.opacity)
    }
}
