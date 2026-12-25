// 艺人导航入口与页面分区，对照 web/src/forms/ArtistDrawer.tsx、components/ArtistProfile.tsx。
import ObiArtist
import ObiSync
import SwiftUI

struct ArtistRoute: Hashable {
    let name: String
}

extension View {
    func artistDestination(model: LedgerModel, covers: CoverLoader?) -> some View {
        navigationDestination(for: ArtistRoute.self) { route in
            ArtistPage(name: route.name, model: model, covers: covers).pushedPage()
        }
    }
}

struct ArtistNameLink: View {
    let name: String
    var ink: Color = ObiInk.muted

    var body: some View {
        RouteLink(value: ArtistRoute(name: name)) {
            Text(name)
                .foregroundStyle(ink)
                .contentTransition(.opacity)
        }
        .buttonStyle(.borderless)
        .accessibilityHint("打开艺人资料")
    }
}

struct ArtistPage: View {
    let name: String
    let model: LedgerModel
    let covers: CoverLoader?

    var body: some View {
        ArtistPageContent(name: name, model: model, covers: covers)
            .id(Identity(name: Array(name.utf8), client: model.apiClient.map(ObjectIdentifier.init)))
    }

    private struct Identity: Hashable {
        let name: [UInt8]
        let client: ObjectIdentifier?
    }
}

private struct ArtistPageContent: View {
    @State private var page: ArtistPageState
    @State private var resolution: ArtistResolutionSheet.Mode?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    init(name: String, model: LedgerModel, covers: CoverLoader?) {
        _page = State(initialValue: ArtistPageState(name: name, ledger: model, covers: covers))
    }

    var body: some View {
        let collection = page.collection
        let library = page.library
        let ownership = ArtistOwnership(works: library.works, copies: collection.copies,
                                        verification: library.verification, complete: library.complete)
        let loadKey = LoadKey(revision: page.revision(collection.copies), refresh: page.refreshRequest,
                              writeReload: page.writeReload)
        let queued = page.queue
        let checkKey = library.checkRound
        let rejected = Set<UUID>(queued.compactMap { item in
            if case .needsAttention = item.state { return item.id }
            return nil
        })
        ScrollViewReader { scroll in
            ObiDetailPage(title: "艺人") {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 12) {
                        ArtistHero(page: page, collection: collection, changeArtist: { resolution = .change },
                                   searchArtist: { resolution = .search($0) })
                        status
                    }
                    if library.profile?.isBound == true {
                        ArtistCatalogRows(page: page, ownership: ownership).id("artist-catalog").entryTransition()
                        ArtistUnlinked(page: page, copies: ownership.unlinked)
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if let copy = page.picking { ArtistPickingBar(title: copy.title) { page.picking = nil }.entryTransition() }
            }
            .onChange(of: page.picking?.id) { _, new in
                if new != nil {
                    withAnimation(reduceMotion ? nil : LedgerMotion.layout) { scroll.scrollTo("artist-catalog", anchor: .top) }
                }
            }
        }
        .sheet(item: $resolution) { mode in ArtistResolutionSheet(page: page, mode: mode) }
        .onChange(of: queued) { previous, _ in page.observeQueue(previous: previous) }
        .task(id: loadKey) {
            guard lastLoadKey != loadKey else { return }
            let refresh = lastLoadKey?.refresh != loadKey.refresh && loadKey.refresh > 0
            await library.load(page.service, refresh: refresh, resolveIfNeeded: !page.bindingBusy)
            if !Task.isCancelled {
                lastLoadKey = loadKey
                page.finishWriteReload(loadKey.writeReload)
            }
        }
        .task(id: checkKey) { await library.checkReleases(page.service, round: checkKey) }
        .sensoryFeedback(trigger: page.feedback) { _, new in
            guard let new else { return nil }
            return new.success ? .success : .error
        }
        .sensoryFeedback(.error, trigger: rejected) { old, new in !new.subtracting(old).isEmpty }
        .sensoryFeedback(.error, trigger: library.profileError) { _, new in new != nil }
        .sensoryFeedback(.error, trigger: library.catalogError) { _, new in new != nil }
        .ledgerAnimation(value: page.picking?.id)
        .ledgerAnimation(value: typeSize)
        .ledgerAnimation(value: loadKey.revision)
        .ledgerAnimation(value: library.profile)
        .ledgerAnimation(value: library.profileLoading)
        .ledgerAnimation(value: library.profileError)
        .ledgerAnimation(value: library.searchBusy)
        .ledgerAnimation(value: library.searchError)
        .ledgerAnimation(value: library.resolution)
        .ledgerAnimation(value: page.visibleQueue)
        .ledgerAnimation(value: page.feedback)
    }

    @State private var lastLoadKey: LoadKey?

    @ViewBuilder private var status: some View {
        let library = page.library
        if library.profile?.identityInvalid == true {
            ObiBanner("资料身份需重新确认，请更换艺人。", tone: .warning).entryTransition()
        }
        if let error = library.profileError {
            ObiBanner(error, tone: .error, action: page.refresh).entryTransition()
        } else if library.profileLoading {
            ObiBanner(library.refreshingProfile ? "正在更新资料…" : "正在读取艺人资料…", tone: .busy).entryTransition()
        } else if library.profile?.needsResolution == true, !page.bindingBusy {
            ArtistResolutionEntry(library: library) { resolution = .initial }.entryTransition()
        } else if library.profile?.profile == nil, library.profile?.isBound == true {
            ObiBanner("该艺人的详细资料暂未收录。").entryTransition()
        }
        if let error = page.feedback?.message {
            ObiBanner(error, tone: .error).entryTransition()
        }
        ArtistQueueRows(page: page)
    }

    private struct LoadKey: Equatable {
        let revision: ArtistPageState.Revision
        let refresh: Int
        let writeReload: Int
    }
}

/// 为一张副本挑作品时固定在顶部，点下面哪部就关联到哪部。
private struct ArtistPickingBar: View {
    let title: String
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text("为《\(title)》选一部作品").obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Button("取消", action: cancel).buttonStyle(ObiActionStyle(primary: false, quiet: true))
        }
        .padding(.leading, 14).padding(.trailing, 4).frame(minHeight: 44)
        .obiPanel(fill: ObiInk.wash)
        .overlay { RoundedRectangle(cornerRadius: WebMetric.smallRadius).strokeBorder(ObiInk.link) }
        .shadow(color: ObiInk.shadowInk, radius: 6, y: 4)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .accessibilityElement(children: .contain).accessibilityAddTraits(.updatesFrequently)
    }
}

struct ArtistQueueRows: View {
    let page: ArtistPageState
    var copy: ArtistCopy?

    var body: some View {
        let items = copy.map { page.queueEntry(for: $0).map { [$0] } ?? [] } ?? page.visibleQueue
        ForEach(items) { item in
            if item.state == .waiting {
                Label("已排队", systemImage: "clock").obiType(.caption).foregroundStyle(ObiInk.muted)
                    .accessibilityHint(item.summary).entryTransition()
            } else if case .needsAttention(_, let message) = item.state {
                NavigationLink {
                    PendingOperationsView(model: page.ledger)
                } label: {
                    HStack(spacing: 8) {
                        ObiBanner("待处理 · " + message, tone: .warning)
                        Image(systemName: "chevron.right").obiType(.control, .medium).foregroundStyle(ObiInk.muted)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain).entryTransition()
            }
        }
    }
}
