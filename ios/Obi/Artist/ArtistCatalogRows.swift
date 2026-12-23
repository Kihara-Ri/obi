// 分类、收藏筛选、目录进度与作品行，对照 web/src/components/ArtistCatalog/{ArtistCatalog,ArtistWorkItem,WorkBadge}.tsx。
import ObiArtist
import SwiftUI

struct ArtistCatalogRows: View {
    @Bindable var page: ArtistPageState
    let ownership: ArtistOwnership

    var body: some View {
        let library = page.library
        let picking = page.picking
        let filtered = ownership.filtered(library.works, by: page.filter, picking: picking != nil)
        let rows = filtered.filter { $0.category == page.category }
        Section {
            if let picking {
                LabeledContent("为《\(picking.title)》选一部作品") {
                    Button("取消") { page.picking = nil }.buttonStyle(.borderless)
                }
                .entryTransition()
            } else {
                filters.entryTransition()
            }
            Picker("作品分类", selection: $page.category) {
                ForEach(ArtistCategory.allCases, id: \.self) { category in
                    let count = filtered.count { $0.category == category }
                    Text("\(category.label) \(count)\(library.complete ? "" : "+")").tag(category)
                }
            }
            .obiMenuRow("作品分类")
            .id("artist-catalog")
            progress
            if rows.isEmpty, library.complete || page.filter != .all {
                Text(ArtistPresentation.emptyCategory(picking == nil ? page.filter : .all))
                    .foregroundStyle(.secondary).contentTransition(.opacity).entryTransition()
            }
            ForEach(rows) { work in
                let detail = ownership.forWork(work.id)
                ArtistWorkRow(page: page, work: work, ownership: detail)
                    .entryTransition()
                if page.expanded == work.id, picking == nil {
                    ArtistWorkDetails(page: page, work: work, ownership: detail,
                                      others: ownership.otherCopies(for: work.id))
                }
            }
        } header: {
            Text(library.complete ? "作品 \(library.works.count)" : "作品").obiSectionTitle().contentTransition(.opacity)
        }
        .ledgerAnimation(value: page.filter)
        .ledgerAnimation(value: library.complete)
        .ledgerAnimation(value: library.progress)
        .ledgerAnimation(value: library.catalogError)
        .ledgerAnimation(value: library.checkStatus)
        .ledgerAnimation(value: rows.map(\.id))
        .ledgerAnimation(value: ownership)
        .ledgerAnimation(value: page.expanded)
        .ledgerAnimation(value: picking?.id)
    }

    private var filters: some View {
        ViewThatFits(in: .horizontal) {
            filterPicker.pickerStyle(.segmented).fixedSize(horizontal: true, vertical: false)
            filterPicker.pickerStyle(.menu).obiCompactPicker()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var filterPicker: some View {
        Picker("收藏筛选", selection: Binding(get: { page.filter }, set: { filter in
            if ArtistPresentation.filterEnabled(filter, selected: page.filter, ownership: ownership) {
                page.filter = filter
            }
        })) {
            ForEach(ArtistWorkFilter.allCases, id: \.self) { filter in
                Text(ArtistPresentation.filterTitle(filter, ownership: ownership)).tag(filter)
                    .disabled(!ArtistPresentation.filterEnabled(filter, selected: page.filter, ownership: ownership))
            }
        }
    }

    @ViewBuilder private var progress: some View {
        let library = page.library
        if let progress = library.progress {
            ProgressView(progress.label).contentTransition(.opacity).entryTransition()
        }
        if let status = library.checkStatus.label {
            HStack(alignment: .firstTextBaseline) {
                ZStack {
                    if library.checkStatus.canRetry {
                        Image(systemName: "exclamationmark.circle").entryTransition()
                    } else {
                        ProgressView().controlSize(.small).entryTransition()
                    }
                }
                .accessibilityHidden(true)
                Text(status).contentTransition(.opacity)
            }
            .entryTransition()
            if library.checkStatus.canRetry {
                Button("重试核对发行版", action: library.retryChecks).entryTransition()
            }
        }
        if let error = library.catalogError {
            Label(error, systemImage: "exclamationmark.circle").contentTransition(.opacity).entryTransition()
            Button("重试", action: page.refresh).entryTransition()
        }
    }
}

private struct ArtistWorkRow: View {
    let page: ArtistPageState
    let work: ArtistWork
    let ownership: ArtistOwnership.Work
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let badge = ArtistPresentation.badge(ownership)
        let picking = page.picking
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) :
            AnyLayout(HStackLayout(alignment: .center))
        Button { page.open(work) } label: {
            layout {
                ArtistArtworkView(title: work.title, localPath: ownership.copies.compactMap(\.copy.record.cover)
                    .first { !$0.isEmpty }, remotePath: work.artworkPath, page: page, side: 44)
                VStack(alignment: .leading) {
                    Text(work.title).obiType(.body, .semibold).contentTransition(.opacity)
                    Text(ArtistPresentation.workMetadata(work))
                        .obiType(.caption).foregroundStyle(.secondary).contentTransition(.opacity)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if picking != nil {
                    Label("选这部", systemImage: "plus.circle").obiType(.caption).entryTransition()
                } else if let badge {
                    ArtistWorkBadge(badge: badge, wasOwned: ownership.wasOwned)
                        .entryTransition()
                }
            }
            .opacity(badge == nil && picking == nil ? 0.78 : 1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(picking.map { !page.canEdit($0) } ?? false)
        .accessibilityHint(picking.map { "把《\($0.title)》关联到《\(work.title)》" } ??
                           (page.expanded == work.id ? "收起作品" : "展开作品"))
        .ledgerAnimation(value: ownership)
        .ledgerAnimation(value: typeSize)
    }
}

private struct ArtistWorkBadge: View {
    let badge: ArtistPresentation.Badge
    let wasOwned: Bool

    var body: some View {
        let pending = badge.icon == "questionmark"
        HStack(spacing: 3) {
            Image(systemName: badge.icon).imageScale(.small).accessibilityHidden(true)
            Text(badge.title).contentTransition(.opacity)
        }
            .obiType(.caption)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background {
                if !pending && !wasOwned { Capsule().fill(.quaternary) }
                else { Capsule().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: pending ? [3, 2] : [])) }
            }
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(badge.accessibility)
    }
}
