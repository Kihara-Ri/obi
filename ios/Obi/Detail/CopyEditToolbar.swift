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
                    SaleEntryButton(ids: [id], fromBulkBar: false, context: context)
                        .buttonStyle(DrawerButton(primary: true))
                        .entryTransition()
                }
            }
        }
        .sheet(item: $actions.form) { $0.content(ledger: ledger) }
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
