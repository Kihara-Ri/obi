// 副本管理页，分组顺序与编辑入口位置对照 web/src/forms/detail/ManagePage.tsx。
// 换封面在「编辑」里，上架与售出在详情底栏，这里不再重复放入口。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct CopyManagePage: View {
    let record: Record?
    let model: LedgerModel
    let covers: CoverLoader?
    @State private var edit: CopyEditRoute?

    var body: some View {
        let modules = LedgerModules(modules: model.tables.modules)
        ObiDetailPage(title: "管理") {
            if let record {
                let editable = record.revision != nil && record.status != .trash
                ObiFieldRows(fields: CopyDetailPresentation.identityFields(record))
                if editable { entry(.correction, record) }
                if modules.acquisition {
                    CopyPurchaseDetails(record: record, model: model)
                    if editable { entry(.purchase, record) }
                }
                notes(record)
                RecordListingSection(record: record)
                RecordShipmentSection(record: record, model: model)
                RecordTradeSection(record: record)
                RecordFlowSection(record: record).flowContext(model, covers: covers)
            } else { ContentUnavailableView("记录不存在", systemImage: "opticaldisc") }
        }
        .toolbar(.hidden, for: .tabBar)
        .copyEditor($edit, ledger: model, covers: covers)
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: modules)
        .ledgerAnimation(value: model.pending)
    }

    private func entry(_ kind: CopyEditKind, _ record: Record) -> some View {
        ObiEntryButton(kind.rawValue) { edit = CopyEditRoute(kind: kind, record: record) }.entryTransition()
    }

    @ViewBuilder private func notes(_ record: Record) -> some View {
        let copy = record.note?.whenFilled, album = record.noteAlbum?.whenFilled
        if copy != nil || album != nil {
            ObiSection("备注") {
                if let copy { ObiNote(label: "这张副本", text: copy).entryTransition() }
                if let album { ObiNote(label: "这张专辑（所有副本共享）", text: album).entryTransition() }
            }
            .entryTransition()
        }
    }
}

private struct RecordShipmentSection: View {
    let record: Record
    let model: LedgerModel

    var body: some View {
        let shipment = ShipmentReadModel(snapshot: model.snapshot).shipment(for: record)
        Group {
            if let shipment {
                ObiSection("运输") {
                    ObiFieldRows(fields: CopyDetailPresentation.shipmentFields(shipment, copy: record.id))
                }
                .entryTransition()
            }
        }
        .ledgerAnimation(value: shipment)
    }
}
