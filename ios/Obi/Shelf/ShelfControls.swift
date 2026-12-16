// 库存与回收站的菜单和常驻上架分段，对照 web/src/pages/{ShelfPage,ShelfListedSeg}.tsx。
import ObiShelf
import SwiftUI

struct ShelfControls: View {
    let acquisition: Bool
    let hasVinyl: Bool
    @Binding var medium: ShelfMedium
    @Binding var sort: ShelfSort
    var body: some View {
        Menu {
            if hasVinyl {
                Picker("介质", selection: $medium) {
                    ForEach(ShelfMedium.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            Picker("排序方式", selection: $sort) {
                ForEach(ShelfSort.options(acquisition: acquisition, listed: false), id: \.self) {
                    Text($0.label).tag($0)
                }
            }
        } label: {
            Label("筛选和排序", systemImage: medium == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }.buttonStyle(.plain)
    }
}

struct ShelfListedPicker: View {
    let results: ShelfResults
    @Binding var filter: ShelfFilter

    var body: some View {
        ObiSegments(values: ShelfFilter.listingOptions, selection: Binding(
            get: { ShelfPresentation.listingSelection(results.filter) },
            set: { filter = $0 }
        ), enabled: { ShelfPresentation.canChoose($0, results: results) }) { option in
            HStack(spacing: 6) {
                Text(option.label)
                if let count = ShelfPresentation.listingCount(option, results: results) {
                    Text(String(count)).webSize(WebMetric.segmentText, .semibold).monospacedDigit().contentTransition(.numericText())
                }
            }.accessibilityElement(children: .ignore)
                .accessibilityLabel(ShelfPresentation.listingLabel(option, results: results, spoken: true))
        }
        .contentTransition(.opacity)
        .animation(LedgerMotion.fade, value: results.listedCount)
        .animation(LedgerMotion.fade, value: results.unlistedCount)
    }
}

struct ShelfLookupRow: View {
    let term: String
    var body: some View {
        NavigationLink(value: LookupRoute.search(term)) {
            HStack {
                Text("在资料库查「\(Text(term).bold().foregroundColor(ObiInk.text))」").lineLimit(1)
                    .foregroundStyle(ObiInk.muted).contentTransition(.opacity)
                Spacer()
                Text("›").bold().foregroundStyle(ObiInk.link)
            }.obiType(.album).padding(.horizontal, 14).frame(minHeight: 44)
                .background(ObiInk.panel, in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(ObiInk.strongLine, style: StrokeStyle(dash: [3])) }
        }.buttonStyle(.plain).navigationLinkIndicatorVisibility(.hidden)
    }
}

struct ShelfSearchField: View {
    @FocusState private var focused: Bool
    let prompt: String
    @Binding var query: String
    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: "magnifyingglass").obiType(.caption).accessibilityHidden(true).foregroundStyle(ObiInk.muted)
            TextField(prompt, text: $query, prompt: Text(prompt).foregroundColor(ObiInk.faint))
                .focused($focused).obiType(.input).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("清除搜索").buttonStyle(.plain).entryTransition()
            }
        }
        .padding(.horizontal, 12).frame(minHeight: 45).obiPanel()
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(focused ? ObiInk.link : .clear) }
        .ledgerAnimation(value: focused).ledgerAnimation(value: query.isEmpty)
    }
}
