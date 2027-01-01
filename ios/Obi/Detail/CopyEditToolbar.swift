// 编辑和管理入口，对照 web/src/forms/DetailDrawer.tsx 与 detail/ManagePage.tsx。
import ObiCore
import ObiFlow
import SwiftUI
import ObiSync

struct CopyEditRoute: Identifiable, Hashable {
    let kind: CopyEditKind
    let record: Record
    var rejected: PendingOperation?
    var id: CopyEditKind { kind }

    private var target: CopyLink { CopyLink(record.id ?? "") }
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.target == rhs.target && lhs.kind == rhs.kind && lhs.record.revision == rhs.record.revision
            && lhs.rejected?.id == rhs.rejected?.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(target)
        hasher.combine(kind)
        hasher.combine(record.revision)
        hasher.combine(rejected?.id)
    }
}

struct CopyDetailFooter: View {
    let record: Record
    let ledger: LedgerModel
    @Binding var route: CopyEditRoute?
    @Environment(\.tradeContext) private var context
    @State private var actions = ListingActions()
    @State private var sale: StockSale?
    @State private var saleQueued = false
    @State private var listingQueued = false
    @AppStorage("saleChannel") private var lastChannel = "闲鱼"
    var onOperationCompleted: () -> Void = {}

    var body: some View {
        @Bindable var actions = actions
        let trading = LedgerModules(modules: ledger.tables.modules).trading
        let stock = record.status == .domestic || record.status == .overseas
        VStack(spacing: 0) {
            Divider()
            DrawerBar {
                Button("编辑") { route = .init(kind: .metadata, record: record) }
                if trading, stock, let id = record.id, let context {
                    if let action = ListingAvailability(records: [record], snapshot: ledger.snapshot)[id] {
                        ListingActionButton(action: action, record: record, ledger: ledger, actions: actions)
                            .entryTransition()
                    }
                    SaleEntryButton(id: id, context: context) { saleQueued = false; sale = $0 }
                        .buttonStyle(DrawerButton(primary: true))
                        .entryTransition()
                }
            }
        }
        .sheet(item: $actions.form, onDismiss: {
            if listingQueued { listingQueued = false; onOperationCompleted() }
        }) { route in
            route.content(ledger: ledger, onListed: { listingQueued = true })
        }
        // 表单归详情底栏持有，不能随库存状态更新导致的按钮消失而丢掉 onDismiss。
        .sheet(item: $sale, onDismiss: {
            if saleQueued { saleQueued = false; onOperationCompleted() }
        }) { selection in
            SaleSheet(records: selection.records, ledger: ledger, lastChannel: lastChannel,
                      fromBulkBar: false, delivery: selection.delivery) { saleQueued = true }
        }
        .flowFeedback(actions.submission)
        .onChange(of: trading) { _, enabled in if !enabled { actions.form = nil } }
        .ledgerAnimation(value: trading)
        .ledgerAnimation(value: record)
    }
}

extension View {
    func copyEditor(_ route: Binding<CopyEditRoute?>, ledger: LedgerModel, covers: CoverLoader?) -> some View {
        obiEditSheet(item: route, height: \.kind.sheetHeight) { selection in
            CopyEditView(route: selection, ledger: ledger, covers: covers)
        }
    }
}
