// 库存与回收站的菜单和常驻上架分段，对照 web/src/pages/{ShelfPage,ShelfListedSeg}.tsx。
import ObiShelf
import SwiftUI

struct ShelfControls: View {
    let acquisition: Bool
    let hasVinyl: Bool
    @Binding var medium: ShelfMedium
    @Binding var sort: ShelfSort
    var filter: Binding<ShelfFilter>?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let current = filter?.wrappedValue ?? .all
        let listedScope = current == .listed
        let activeSort = sort.effective(acquisition: acquisition, listed: listedScope)
        let filtered = ShelfPresentation.hasActiveFilters(medium: hasVinyl ? medium : .all, filter: current)
        let icon = filtered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
        Menu {
            if let filter {
                Toggle("只看未核对", isOn: Binding(
                    get: { filter.wrappedValue == .review },
                    set: { filter.wrappedValue = $0 ? .review : .all }
                ))
            }
            if hasVinyl {
                Picker("介质", selection: $medium) {
                    ForEach(ShelfMedium.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            Picker("排序方式", selection: Binding(get: { activeSort }, set: { sort = $0 })) {
                ForEach(ShelfSort.options(acquisition: acquisition, listed: listedScope), id: \.self) {
                    Text($0.label).tag($0)
                }
            }
        } label: {
            Label("筛选和排序", systemImage: icon)
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
        }
        .accessibilityValue(filtered ? "筛选中" : "")
        .ledgerAnimation(value: icon)
    }
}

struct ShelfListedPicker: View {
    let results: ShelfResults
    @Binding var filter: ShelfFilter

    var body: some View {
        Picker("上架筛选", selection: Binding(
            get: { ShelfPresentation.listingSelection(results.filter) },
            set: { if ShelfPresentation.canChoose($0, results: results) { filter = $0 } }
        )) {
            ForEach(ShelfFilter.listingOptions, id: \.self) { option in
                let enabled = ShelfPresentation.canChoose(option, results: results)
                Text(ShelfPresentation.listingLabel(option, results: results))
                    .foregroundStyle(enabled ? .primary : .tertiary)
                    .tag(option)
                    .accessibilityLabel(ShelfPresentation.listingLabel(option, results: results, spoken: true))
                    .disabled(!enabled)
            }
        }
        .pickerStyle(.segmented)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden, edges: .all)
        .contentTransition(.opacity)
        .animation(LedgerMotion.fade, value: results.listedCount)
        .animation(LedgerMotion.fade, value: results.unlistedCount)
    }
}

struct ShelfDisplayButton: View {
    @Binding var display: ShelfDisplay
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            display = display.other
        } label: {
            Label(display.other.label, systemImage: display.other.icon)
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
        }
        .ledgerAnimation(value: display)
    }
}
