// 在想要与委托表单选作品，搜索和艺人分类复用查询页，对照 web/src/forms/ReserveAlbumSearch.tsx。
import ObiCatalog
import ObiSync
import SwiftUI

struct ReserveCatalogSearch: View {
    let model: LedgerModel
    @Binding var selection: ReserveCatalogSelection
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var input = ""
    @State private var request: Request?
    @State private var found: CatalogTextResults?
    @State private var busy = false
    @State private var error: String?

    private struct Request: Equatable {
        let id = UUID()
        let query: String
    }

    private var service: LookupService { .init(entry: entryCatalog(ledger: model)) }

    var body: some View {
        ObiList {
            Section {
                HStack {
                    TextField("专辑名或艺人", text: $input)
                        .focused($focused)
                        .submitLabel(.search)
                        .onSubmit { search(input) }
                        .accessibilityLabel("搜索专辑")
                    Button("搜索", systemImage: "magnifyingglass") { search(input) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if busy {
                ProgressView("搜索中…").entryTransition()
            } else if let error {
                Text(error).entryTransition()
                Button("重试") { search(request?.query ?? input) }.entryTransition()
            } else if let found {
                LookupTextResults(found: found, service: service, retry: { search(request?.query ?? input) }) { albums in
                    ReserveCatalogResults(albums: albums, model: model, selection: $selection)
                }
                .id(request?.id)
                .entryTransition()
            }
        }
        .navigationTitle("选专辑")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { dismiss() }
            }
        }
        .task(id: request) {
            guard let request else { return }
            do {
                let response = try await service.search(.text(request.query), medium: .auto)
                try Task.checkCancellation()
                found = response.text
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            busy = false
        }
        .sensoryFeedback(.selection, trigger: selection.picks.map(\.id))
        .ledgerAnimation(value: busy)
        .ledgerAnimation(value: found)
        .ledgerAnimation(value: error)
    }

    private func search(_ value: String) {
        let query = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        focused = false
        busy = true
        found = nil
        error = nil
        request = Request(query: query)
    }
}

struct ReserveSelectedAlbums: View {
    @Binding var selection: ReserveCatalogSelection
    let model: LedgerModel
    let withDeposit: Bool
    @Environment(\.coverLoader) private var covers

    var body: some View {
        ReserveGroupedRows(items: selection.picks) { pick, grouped in
            let sources = [pick.album.cover, pick.album.caaURL?.absoluteString].compactMap { $0 }.filter { !$0.isEmpty }
            ExpandableArtwork(source: nil, loader: covers, lastSynced: model.lastSynced,
                              catalogSources: sources, title: pick.album.title, side: 44) {
                HStack {
                    VStack(alignment: .leading) {
                        Text(pick.album.title).obiType(.body, .semibold)
                        let subtitle = [grouped ? "" : pick.artist, pick.album.year].filter { !$0.isEmpty }
                        if !subtitle.isEmpty { Text(subtitle.joined(separator: " · ")).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Button(role: .destructive) { selection.toggle(pick.album) } label: {
                        Image(systemName: "xmark.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("移除《\(pick.album.title)》")
                }
            }
            .entryTransition()
            if withDeposit {
                ReserveDepositRow(value: Binding(get: { pick.deposit }, set: { selection.updateDeposit($0, for: pick.id) }))
                    .entryTransition()
            }
        }
    }
}
