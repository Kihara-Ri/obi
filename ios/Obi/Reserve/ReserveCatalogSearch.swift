// 在想要与委托表单选作品，搜索和艺人分类复用查询页，对照 web/src/forms/ReserveAlbumSearch.tsx。
import ObiCatalog
import ObiSync
import SwiftUI

/// 直接放进表单的列表，不另开一页。
struct ReserveCatalogSearch: View {
    let model: LedgerModel
    @Binding var selection: ReserveCatalogSelection
    @Environment(\.accessibilityReduceMotion) private var reduced
    @FocusState private var focused: Bool
    @State private var input = ""
    @State private var request: Request?
    @State private var found: CatalogTextResults?
    @State private var foundID: UUID?
    @State private var busy = false
    @State private var error: String?

    private struct Request: Equatable {
        let id = UUID()
        let query: String
    }

    private var service: LookupService { .init(entry: entryCatalog(ledger: model)) }

    var body: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(ObiInk.faint).accessibilityHidden(true)
                TextField("专辑名或艺人", text: $input)
                    .focused($focused).submitLabel(.search).autocorrectionDisabled()
                    .onSubmit { search(input) }
                    .accessibilityLabel("搜索专辑")
                Button { search(input) } label: {
                    Group { if busy { ProgressView() } else { Image(systemName: "chevron.right") } }
                        .foregroundStyle(blank ? ObiInk.faint : ObiInk.black)
                        .frame(width: 44, height: 34)
                        .background(blank ? ObiInk.track : ObiInk.yellow, in: .rect(cornerRadius: 10))
                }
                .buttonStyle(.borderless).disabled(busy || blank)
                .accessibilityLabel(busy ? "搜索中" : "搜索")
            }
            .obiType(.body)
            .ledgerAnimation(value: busy).ledgerAnimation(value: blank)
            .task(id: request) { await load() }
            .sensoryFeedback(.selection, trigger: selection.picks.map(\.id))
            if let error {
                HStack {
                    Text(error).foregroundStyle(ObiInk.red)
                    Spacer()
                    Button("重试") { search(request?.query ?? input) }.buttonStyle(.borderless)
                }
                .obiType(.control).entryTransition()
            }
        } footer: {
            if found == nil { ReserveSearchGuide().obiFormMargin(top: 20, bottom: 6).entryTransition() }
        }
        if let found {
            // 结果直接铺在面板上，不让系统表单切成几块底色。
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    LookupTextResults(found: found, service: service, retry: { search(request?.query ?? input) }) { albums in
                        ReserveCatalogResults(albums: albums, model: model, selection: $selection)
                    }
                    .id(foundID)
                    .entryTransition()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
        }
    }

    private var blank: Bool { input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func search(_ value: String) {
        let query = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        focused = false
        busy = true
        animate { error = nil }
        request = Request(query: query)
    }

    // 旧结果留到新结果回来再换，高度只变一次。
    private func load() async {
        guard let request else { return }
        do {
            let response = try await service.search(.text(request.query), medium: .auto)
            try Task.checkCancellation()
            animate {
                found = response.text
                foundID = request.id
            }
        } catch {
            guard !Task.isCancelled else { return }
            animate { self.error = error.localizedDescription }
        }
        busy = false
    }

    // 结果是列表里的多行，增减要用显式动画。
    private func animate(_ change: () -> Void) { withAnimation(reduced ? nil : LedgerMotion.layout, change) }
}

/// 还没搜时的图标引导，对照网页 SearchGuide。
private struct ReserveSearchGuide: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            step("艺人", "person")
            arrow
            step("专辑", "opticaldisc")
            arrow
            step("到手扫码", "barcode.viewfinder")
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("按艺人或专辑名搜索，版本等买到后扫条码确定")
    }

    private func step(_ title: String, _ icon: ObiGlyph) -> some View {
        VStack(spacing: 6) {
            ObiIcon(icon, 22).foregroundStyle(ObiInk.text).frame(width: 46, height: 46)
                .background(ObiInk.track, in: Circle())
            Text(title).obiType(.caption).foregroundStyle(ObiInk.muted)
        }
        .frame(minWidth: 56)
    }

    private var arrow: some View {
        Image(systemName: "chevron.right").obiType(.control).foregroundStyle(ObiInk.faint).frame(height: 46)
    }
}
