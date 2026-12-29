// 卡片视图的一张副本，与列表行一样只接收自己的数据。对照 web/src/components/Cards.tsx。
import ObiCore
import ObiFlow
import SwiftUI

struct ShelfRecordCard: View {
    let record: Record
    let action: ListingDetails.Action?
    let shelf: ShelfRowContext
    var quantity = 1

    var body: some View {
        let flow = shelf.flow
        let selecting = flow.selection.isSelecting
        let choosing = selecting && record.selectable
        let selected = choosing && record.id.map(flow.selection.ids.contains) == true
        let sale = StockSale.eligible(record, trading: shelf.modules.trading)
        if let id = record.id {
            VStack(spacing: 0) {
                ShelfLink(copy: CopyLink(id), artist: record.artist, cover: record.cover, radius: 0) { content }
                    .navigationLinkIndicatorVisibility(.hidden)
                    .buttonStyle(.plain)
                    .disabled(selecting)
                    .contextMenu {
                        if !selecting {
                            StockSaleButton(record: record, model: shelf.model, flow: flow)
                            if let action {
                                ListingActionButton(action: action, record: record, ledger: shelf.model, actions: shelf.listing)
                            }
                        }
                    }
                if quantity>1 { Text("库存 ×\(quantity)").obiBadge(ObiInk.muted).entryTransition() }
                if !selecting && sale {
                    StockSaleButton(record: record, model: shelf.model, flow: flow)
                        .buttonStyle(ShelfSaleStyle()).entryTransition()
                }
            }
            .accessibilityHidden(choosing)
            .overlay {
                if choosing {
                    Button { flow.selection.toggle(record) } label: { mark(selected) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(record.title?.whenFilled ?? "未命名专辑")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .entryTransition()
                }
            }
            .ledgerAnimation(value: selecting).ledgerAnimation(value: selected)
            .modifier(ShelfRegionMotion(overseas: shelf.overseas))
        }
    }

    private var content: some View {
        ShelfCard(record: record, covers: shelf.covers, lastSynced: shelf.model.lastSynced,
                  acquisition: shelf.modules.acquisition, trading: shelf.modules.trading,
                  circulation: shelf.modules.circulation)
    }

    private func mark(_ selected: Bool) -> some View {
        Color.clear.contentShape(Rectangle()).overlay(alignment: .topTrailing) {
            Image(systemName: selected ? "checkmark.square.fill" : "square")
                .font(.system(size: 16)).foregroundStyle(selected ? ObiInk.yellow : .white)
                .padding(9).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                .padding(8).accessibilityHidden(true)
        }
    }
}
