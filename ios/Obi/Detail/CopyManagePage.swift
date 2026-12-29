// 副本管理页，每组一张图标卡片，编辑入口在卡片右上角。分组顺序对照 web/src/forms/detail/ManagePage.tsx。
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
                identity(record, editable: editable)
                if modules.acquisition {
                    CopyPurchaseDetails(record: record, model: model, edit: editable ? entry(.purchase, record) : nil).entryTransition()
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

    private func entry(_ kind: CopyEditKind, _ record: Record) -> ObiSectionEdit {
        ObiSectionEdit(label: kind.rawValue) { edit = CopyEditRoute(kind: kind, record: record) }
    }

    private func identity(_ record: Record, editable: Bool) -> some View {
        FitRow(gap: 12, lineGap: 4, stretch: true) {
            VStack(alignment: .leading, spacing: 2) {
                if let label = record.label?.whenFilled {
                    Text(label).obiType(.row, .semibold).foregroundStyle(ObiInk.text).accessibilityLabel("编号 " + label).entryTransition()
                }
                Text(CopyDetailPresentation.identityNote(record)).obiType(.caption).foregroundStyle(ObiInk.faint)
                    .contentTransition(.opacity)
            }
            .monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
            if editable {
                ObiEditLink(entry(.correction, record), title: CopyEditKind.correction.rawValue)
                    .frame(maxWidth: .infinity, alignment: .trailing).entryTransition()
            }
        }
        .padding(.horizontal, 2)
    }

    @ViewBuilder private func notes(_ record: Record) -> some View {
        let copy = record.note?.whenFilled, album = record.noteAlbum?.whenFilled
        if copy != nil || album != nil {
            ObiSection("备注", icon: .web(.quote)) {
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
                ObiSection("运输", icon: .web(.modulePlane)) {
                    ObiFieldRows(fields: CopyDetailPresentation.shipmentFields(shipment, copy: record.id))
                }
                .entryTransition()
            }
        }
        .ledgerAnimation(value: shipment)
    }
}
