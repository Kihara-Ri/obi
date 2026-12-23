// 查询标签和副本核对入口，对照 web/src/pages/{LookupPage,PendingReleases}.tsx。
import ObiCatalog
import ObiCore
import ObiEntry
import ObiSync
import SwiftUI
enum LookupRoute: Hashable {
    case verify(recordID: String)
    case search(String)
}

struct LookupRootView: View {
    let model: LedgerModel
    let covers: CoverLoader?
    var route: LookupRoute?

    @State private var session: LookupSession
    @State private var input = ""
    @State private var scanning = false
    @State private var store = false
    @State private var handedOff = false
    @State private var focusAfterScanner = false
    @FocusState private var searchFocused
    @AppStorage("lookup-recent") private var recentData = Data()
    @AppStorage("lookup-medium") private var preferredMedium = LookupMedium.auto
    @Environment(\.dynamicTypeSize) private var typeSize

    init(model: LedgerModel, covers: CoverLoader?, route: LookupRoute? = nil, openStore: Bool = false, initialInput: String = "") {
        _store = State(initialValue: openStore)
        _input = State(initialValue: initialInput)
        self.model = model
        self.covers = covers
        self.route = route
        _session = State(initialValue: LookupSession(ledger: model))
    }

    var body: some View {
        @Bindable var state = session
        ObiList {
            LookupVerificationRows(session: session)
            if let error = session.searchError { Text(error).entryTransition() }
            if let query = session.searching {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            ProgressView().accessibilityHidden(true)
                            Text("查询中…")
                        }
                        Text(progressSources(query)).obiType(.control).foregroundStyle(.secondary)
                            .contentTransition(.opacity)
                        Button("停止查询", action: session.cancelSearch).buttonStyle(.borderless)
                    }
                }
                .entryTransition()
            } else if let result = session.result {
                LookupResults(result: result, context: .init(session: session, covers: covers, medium: preferredMedium),
                              retry: { search(result.query.value) })
                    .id(result.query.value)
                    .entryTransition()
            } else if session.searchError == nil {
                recentRows.entryTransition()
                LookupPendingRows(session: session, covers: covers, start: startVerification)
                    .entryTransition()
            }
        }
        .listStyle(.plain).navigationTitle("查询")
        .safeAreaInset(edge: .top, spacing: 0) {
            LookupControls(input: Binding(get: { input }, set: editedInput),
                           medium: Binding(get: { preferredMedium }, set: changeMedium),
                           focused: $searchFocused, busy: session.searching != nil || session.submitting,
                           scan: { scanning = true }, submit: { search(input) },
                           openStore: { searchFocused = false; store = true })
        }
        .sheet(isPresented: $store) {
            StoreScanner(model: model, covers: covers) { code in
                store = false
                search(code)
            }
        }
        .sheet(isPresented: $scanning, onDismiss: {
            if focusAfterScanner {
                focusAfterScanner = false
                searchFocused = true
            }
        }) {
            BarcodeScanSheet(onScan: { search($0) }, onManualEntry: { focusAfterScanner = true })
        }
        .sheet(item: $state.prefill) { selection in
            LookupAddRecordView(ledger: model, catalog: session.service.entry, covers: covers, selection: selection) {
                session.announce("已排队")
            }
        }
        .overlay(alignment: .bottom) {
            if let feedback = session.feedback, feedback.showMessage,
               !feedback.clearsInput || session.operations.isEmpty {
                Text(feedback.message).obiType(.control).padding(.horizontal).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.bottom, 8)
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.updatesFrequently)
                    .contentTransition(.opacity)
                    .entryTransition()
            }
        }
        .sensoryFeedback(trigger: session.feedback) { _, next in
            next.map { $0.success ? .success : .error }
        }
        .task(id: session.feedback?.id) {
            guard let id = session.feedback?.id else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            session.dismissFeedback(id)
        }
        .onChange(of: session.feedback) { _, feedback in
            if feedback?.clearsInput == true { input = "" }
        }
        .onDisappear { session.cancelSearch() }
        .task(id: route) {
            if case .search(let term) = route, !handedOff {
                handedOff = true
                search(term)
                return
            }
            guard case .verify(let id) = route, session.target == nil,
                  let record = session.records.first(where: { $0.id == id }),
                  LookupOwnership.needsVerification(record) else { return }
            startVerification(record)
        }
        .ledgerAnimation(value: session.searching)
        .ledgerAnimation(value: session.result)
        .ledgerAnimation(value: session.searchError)
        .ledgerAnimation(value: session.feedback)
        .ledgerAnimation(value: session.operations)
        .ledgerAnimation(value: recentData)
        .ledgerAnimation(value: typeSize)
    }

    @ViewBuilder private var recentRows: some View {
        let recent = LookupRecent.decode(recentData)
        if !recent.isEmpty {
            Section(title: "最近查过") {
                ForEach(recent.map(LookupRecentItem.init), id: \.id) { item in
                    Button(item.value) { search(item.value) }
                        .contentTransition(.opacity)
                        .entryTransition()
                }
                Button("清除") { recentData = LookupRecent.encode([]) }
                    .accessibilityLabel("清除最近查询")
            }
        }
    }

    private func progressSources(_ query: LookupQuery) -> String {
        let sources: [ReleaseSource] = switch query {
        case .barcode: lookupSources(.barcode, medium: preferredMedium)
        case .catalog: lookupSources(.catalog, medium: preferredMedium)
        case .text: [.musicbrainz, .discogs]
        }
        return sources.map(\.label).joined(separator: " · ")
    }

    private func editedInput(_ text: String) {
        guard text != input, !session.submitting else { return }
        input = text
        session.clearSearch()
    }

    private func changeMedium(_ next: LookupMedium) {
        guard next != preferredMedium, session.searching == nil else { return }
        preferredMedium = next
        if let result = session.result { search(result.query.value) }
    }

    private func search(_ text: String, fallback: String? = nil) {
        input = text
        searchFocused = false
        session.search(text, medium: preferredMedium, fallback: fallback) { result, value in
            if result.query.value != value { input = result.query.value }
            recentData = LookupRecent.encode(LookupRecent.adding(value, to: LookupRecent.decode(recentData)))
        }
    }

    private func startVerification(_ record: Record) {
        session.setTarget(record)
        let request = VerificationSearch(record: record)
        search(request.input, fallback: request.fallback)
    }
}

private struct LookupRecentItem {
    let value: String
    var id: [UInt8] { Array(value.utf8) }
}

extension View {
    func lookupVerificationDestination(model: LedgerModel, covers: CoverLoader?) -> some View {
        navigationDestination(for: LookupRoute.self) { route in
            LookupRootView(model: model, covers: covers, route: route)
        }
    }
}
