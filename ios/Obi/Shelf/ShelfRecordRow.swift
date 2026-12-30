// 库存的一行，对照 web/src/components/Cards.tsx 的 AlbumCard。勾选框在原地展开，把专辑推向右侧。
// 只接收这一行的数据。若把整份账本传进来，每次变化都要逐行比较整本账，张数一多就卡。
import ObiCore
import ObiFlow
import ObiSync
import ObiShelf
import SwiftUI

/// 各行共用的对象和模块开关，不放副本数组。
struct ShelfRowContext {
    let model: LedgerModel
    let covers: CoverLoader?
    let flow: InventoryFlowActions
    let listing: ListingActions
    let modules: LedgerModules
    let overseas: Bool
}

/// 预先算好的一行。
struct ShelfRowItem: Identifiable, Equatable {
    let entry: InventoryEntryItem
    let action: ListingDetails.Action?
    let hint: Bool
    var quantity = 1
    var memberIDs: [String] = []
    var id: InventoryEntryItem.ID { entry.id }
}

extension Record {
    var selectable: Bool { id != nil && (status == .overseas || status == .domestic) }
}

struct ShelfRecordRow: View {
    let item: ShelfRowItem
    let shelf: ShelfRowContext
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let flow = shelf.flow
        let selecting = flow.selection.isSelecting
        let record = item.entry.record
        let choosing = selecting && record?.selectable == true
        let count = item.memberIDs.filter(flow.selection.ids.contains).count
        let selected = choosing && (item.memberIDs.isEmpty ? record?.id.map(flow.selection.ids.contains) == true : count > 0)
        // 选择前后保持同一棵视图，系统才能给位移做动画。
        VStack(spacing: 0) {
            if let record, let id = record.id, StockSale.eligible(record, trading: shelf.modules.trading) {
                StockSwipeRow(id: id, flow: flow, hint: item.hint, enabled: !selecting, count: item.action == nil ? 1 : 2) {
                    line(choosing: choosing, selected: selected, selecting: selecting)
                } actions: {
                    if let action = item.action {
                        ListingActionButton(action: action, record: record, ledger: shelf.model,
                                            actions: shelf.listing, swipeFlow: flow)
                            .buttonStyle(StockSwipeStyle(primary: false))
                    }
                    StockSaleButton(record: record, model: shelf.model, flow: flow)
                        .buttonStyle(StockSwipeStyle(primary: true))
                }
            } else {
                line(choosing: choosing, selected: selected, selecting: selecting)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, WebMetric.rowPadding)
            }
        }
        .accessibilityHidden(choosing)
        .overlay {
            if choosing, let record {
                if item.memberIDs.count > 1 {
                    ShelfLotQuantityMenu(title: record.title ?? "专辑", members: item.memberIDs, selection: flow.selection,
                                         change: { flow.selection.setQuantity($0, in: item.memberIDs) })
                } else {
                Button { flow.selection.toggle(record) } label: { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel([record.title, record.artist].compactMap { $0?.whenFilled }.joined(separator: "，"))
                    .accessibilityValue(selected ? "已选择" : "未选择")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .animation(reduced ? nil : LedgerMotion.layout, value: choosing)
        .ledgerAnimation(value: selected)
        .modifier(ShelfRegionMotion(overseas: shelf.overseas))
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
        .alignmentGuide(.listRowSeparatorLeading) { _ in 16 }
        .listRowSeparatorTint(ObiInk.line)
    }

    private func line(choosing: Bool, selected: Bool, selecting: Bool) -> some View {
        HStack(spacing: 0) {
            ShelfCheck(selected: selected)
                .opacity(choosing && item.memberIDs.count <= 1 ? 1 : 0)
                .frame(width: choosing ? (item.memberIDs.count > 1 ? 54 : WebMetric.checkLead + WebMetric.rowGap) : 0, alignment: .leading)
            InventoryEntryRow(entry: item.entry, acquisition: shelf.modules.acquisition, covers: shelf.covers,
                              lastSynced: shelf.model.lastSynced, showPending: shelf.flow.showPending, quantity: item.quantity,
                              sharedPhotoCount: item.entry.record.flatMap { StockLots.photoSource(for: $0, among: shelf.model.tables.copies).photoCount })
                .disabled(selecting)
        }
    }
}

/// 圆形勾选框。选中靠对勾区分，不只靠底色。
struct ShelfCheck: View {
    let selected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Circle().fill(selected ? ObiInk.yellow : ObiInk.track)
            .overlay { Circle().strokeBorder(selected ? ObiInk.yellow : ObiInk.strongLine, lineWidth: 2) }
            .overlay {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ObiInk.black).opacity(selected ? 1 : 0)
                    .scaleEffect(reduced || selected ? 1 : 0.4)
            }
            .frame(width: WebMetric.checkSide, height: WebMetric.checkSide)
            .frame(width: WebMetric.checkLead).accessibilityHidden(true)
    }
}

/// 数量菜单覆盖现有行，选择模式不会展开十条相同的记录。
struct ShelfLotQuantityMenu: View {
    let title: String
    let members: [String]
    let selection: InventorySelection
    var card = false
    let change: (Int) -> Void

    var body: some View {
        let count = members.filter(selection.ids.contains).count
        Menu {
            ForEach(0...members.count, id: \.self) { n in
                Button {
                    change(n)
                } label: {
                    if n == count { Label("\(n) 张 · 已选择", systemImage: "checkmark") }
                    else { Text(n == members.count ? "全部 \(n) 张" : "\(n) 张") }
                }
            }
        } label: {
            Text("\(count)/\(members.count)")
                .obiType(.caption, .semibold).foregroundStyle(ObiInk.text)
                .monospacedDigit().padding(6).background(ObiInk.track, in: Capsule())
                .padding(card ? 8 : 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: card ? .topTrailing : .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("选择 \(title) 的数量")
        .accessibilityValue("已选择 \(count) / \(members.count) 张")
    }
}
