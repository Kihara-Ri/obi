// 作品目录：收藏筛选、分类胶囊、读取进度与作品列表。对照 web/src/components/ArtistCatalog/ArtistCatalog.tsx。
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
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("作品").obiType(.page, .semibold).foregroundStyle(ObiInk.text)
                if library.complete {
                    Text(library.works.count, format: .number).obiType(.caption, .medium).monospacedDigit()
                        .foregroundStyle(ObiInk.muted).contentTransition(.numericText()).entryTransition()
                }
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            if picking == nil { filters.entryTransition() }
            ObiCategoryBar(values: ArtistCategory.allCases, selection: $page.category, label: \.label) { category in
                "\(filtered.count { $0.category == category })\(library.complete ? "" : "+")"
            }
            .accessibilityElement(children: .contain).accessibilityLabel("作品分类")
            progress
            if rows.isEmpty, library.complete || page.filter != .all {
                ObiBanner(ArtistPresentation.emptyCategory(picking == nil ? page.filter : .all)).entryTransition()
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { work in
                    ArtistWorkRow(page: page, work: work, ownership: ownership.forWork(work.id),
                                  others: ownership.otherCopies(for: work.id))
                        .entryTransition()
                }
            }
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
        ObiSegments(values: ArtistWorkFilter.allCases, selection: $page.filter, height: 36, enabled: { filter in
            ArtistPresentation.filterEnabled(filter, selected: page.filter, ownership: ownership)
        }) { filter in
            HStack(spacing: 5) {
                if filter != .all {
                    Image(systemName: filter == .owned ? "checkmark" : "questionmark").obiType(.detail, .bold)
                        .accessibilityHidden(true)
                }
                Text(ArtistPresentation.filterTitle(filter, ownership: ownership)).monospacedDigit()
                    .contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("收藏筛选")
    }

    @ViewBuilder private var progress: some View {
        let library = page.library
        if let progress = library.progress {
            ObiBanner(progress.label, tone: .busy).entryTransition()
        }
        if let status = library.checkStatus.label {
            if library.checkStatus.canRetry {
                ObiBanner(status, tone: .warning, action: library.retryChecks).entryTransition()
            } else {
                ObiBanner(status, tone: .busy).entryTransition()
            }
        }
        if let error = library.catalogError {
            ObiBanner(error, tone: .error, action: page.refresh).entryTransition()
        }
    }
}
