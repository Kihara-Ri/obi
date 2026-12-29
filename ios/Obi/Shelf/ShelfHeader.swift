// ShelfPage 和 GalleryPage 的手机顶栏。中间切换不跟左右操作区一起移动。
import ObiCore
import ObiFlow
import SwiftUI

struct ShelfHeader: View {
    let modules: LedgerModules
    @Binding var gallery: Bool
    @Binding var selection: InventorySelection
    let visible: [Record]
    let count: Int
    let canAdd: Bool
    let export, add, batch: () -> Void
    var body: some View {
        let empty = InventorySelection.selectableIDs(in: visible).isEmpty
        CollectionHeader(gallery: $gallery, switchable: modules.showcase && !modules.galleryHome,
                         title: selection.isSelecting ? (count == 0 ? "选择专辑" : "已选 \(count) 张") :
                            modules.circulation ? "库存" : "我的收藏", selecting: selection.isSelecting) {
            if selection.isSelecting || !empty {
                Button(selection.isSelecting ? "取消" : "选择") {
                    if selection.isSelecting { selection.exit() } else { selection.begin() }
                }.headerAction().entryTransition()
            }
            Spacer()
            if selection.isSelecting {
                Button(selection.allSelected(in: visible) ? "全不选" : "全选") {
                    selection.toggleAll(in: visible)
                }.disabled(empty).headerAction()
            } else {
                Button("导出", action: export).headerAction()
                    .accessibilityLabel("导出唱片一览（PDF）")
                if canAdd {
                    if modules.acquisition {
                        Menu {
                            Button("添加专辑", systemImage: "plus", action: add)
                            Button("批量采购", systemImage: "square.stack", action: batch)
                        } label: { addLabel }.accessibilityLabel("添加")
                    } else { Button(action: add) { addLabel }.accessibilityLabel("添加") }
                }
            }
        }.ledgerAnimation(value: selection).ledgerAnimation(value: empty)
    }
    private var addLabel: some View {
        Text("＋").webSize(WebMetric.addSize, WebWeight.primary).frame(width: WebMetric.addSide, height: WebMetric.addSide)
            .foregroundStyle(ObiInk.black).background(ObiInk.yellow, in: Circle())
            .shadow(color: ObiInk.glow, radius: WebMetric.addRadius, y: WebMetric.addY)
    }
}

private extension View {
    func headerAction() -> some View {
        padding(.horizontal, WebMetric.actionInset + 1).frame(minHeight: WebMetric.actionHeight)
            .headerGlass().contentShape(Capsule())
    }
}

struct CollectionHeader<Actions: View>: View {
    @Binding var gallery: Bool
    let switchable: Bool
    let title: String
    var selecting = false
    @ScaledMetric(relativeTo: .body) private var fitWidth: CGFloat = 362
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        ViewThatFits(in: .horizontal) {
            ZStack {
                center.fixedSize()
                HStack(spacing: WebMetric.actionGap, content: actions)
            }.frame(minWidth: switchable && !selecting ? fitWidth : fitWidth * 0.85)
            VStack(spacing: 8) { center; HStack(spacing: WebMetric.actionGap, content: actions) }
        }
        .webSize(WebMetric.actionSize, WebWeight.button).buttonStyle(.plain).foregroundStyle(ObiInk.text)
        .padding(.horizontal, 16).padding(.vertical, 12).padding(.bottom, 6).headerShield()
        .ledgerPageMotion(header: true)
        .ledgerAnimation(value: switchable).ledgerAnimation(value: fitWidth)
    }
    @ViewBuilder private var center: some View {
        if switchable && !selecting {
            HeaderSwitch(value: $gallery, choices: [false, true]) { $0 ? "展示" : "库存" }
        } else {
            Text(title).webSize(WebMetric.titleSize, .semibold).contentTransition(.numericText()).headerLabel()
        }
    }
}
