// 目录结果分开浏览封面、展开作品与选中，适用于直接搜索和艺人作品。对照 web/src/forms/ReserveHit.tsx。
import ObiCatalog
import ObiSync
import SwiftUI

struct ReserveCatalogResults: View {
    let albums: [CatalogAlbum]
    let model: LedgerModel
    @Binding var selection: ReserveCatalogSelection
    @State private var gallery: ReserveCatalogPick?

    private var rows: [ReserveCatalogPick] { albums.map { ReserveCatalogPick(album: $0) } }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                ReserveCatalogResultRow(album: row.album, model: model, selected: selection.contains(row.album),
                                        zoom: { gallery = row }, toggle: { selection.toggle(row.album) })
                    .entryTransition()
            }
        }
        .fullScreenCover(item: $gallery) { initial in
            ReserveCatalogCovers(rows: rows, model: model, initialID: initial.id)
        }
        .ledgerAnimation(value: rows)
    }
}

private struct ReserveCatalogResultRow: View {
    let album: CatalogAlbum
    let model: LedgerModel
    let selected: Bool
    let zoom: () -> Void
    let toggle: () -> Void
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button(action: zoom) { LookupAlbumArtwork(album: album, model: model) }
                    .accessibilityLabel("查看《\(album.title)》封面")
                Button { ObiHaptics.tick(); expanded.toggle() } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(album.title).obiType(.body, .semibold)
                        Text([album.artist, album.year, album.kindLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                            .obiType(.caption).foregroundStyle(ObiInk.muted)
                    }
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .foregroundStyle(ObiInk.text)
                .accessibilityValue(expanded ? "已展开" : "已收起")
                Button(action: toggle) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "plus.circle")
                        .obiType(.page)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(selected ? "取消选择《\(album.title)》" : "选《\(album.title)》")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            .buttonStyle(.borderless)
            if expanded {
                LookupAlbumAboutRows(album: album, service: .init(entry: entryCatalog(ledger: model)))
                    .entryTransition()
            }
        }
        .padding(.vertical, 8)
        .overlay(alignment: .top) { ObiInk.line.frame(height: 1) }
        .ledgerAnimation(value: expanded)
        .ledgerAnimation(value: selected)
    }
}

private struct ReserveCatalogCovers: View {
    let rows: [ReserveCatalogPick]
    let model: LedgerModel
    @State private var selected: String
    @Environment(\.dismiss) private var dismiss

    init(rows: [ReserveCatalogPick], model: LedgerModel, initialID: String) {
        self.rows = rows
        self.model = model
        _selected = State(initialValue: initialID)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { frame in
                TabView(selection: $selected) {
                    ForEach(rows) { pick in
                        LookupAlbumArtwork(album: pick.album, model: model, side: min(frame.size.width, frame.size.height))
                            .accessibilityHidden(false)
                            .accessibilityLabel("《\(pick.album.title)》封面")
                            .tag(pick.id)
                    }
                }
                .tabViewStyle(.page)
            }
            .navigationTitle(rows.first { $0.id == selected }?.album.title ?? "封面")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .background(.black)
            .environment(\.colorScheme, .dark)
        }
    }
}
