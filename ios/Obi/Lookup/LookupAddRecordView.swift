// 将选中的公开版本带入同一张新增表单，入库与委托匹配共用写入流程。
import ObiCore
import ObiEntry
import ObiSync
import SwiftUI

struct LookupAddRecordView: View {
    let ledger: LedgerModel
    let catalog: CatalogService
    let covers: CoverLoader?
    let selection: LookupEntrySelection
    let onSaved: () -> Void

    @State private var prepared: RecordEntryModel?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.ledgerReauthorization) private var reauthorize

    var body: some View {
        Group {
            if let prepared {
                AddRecordView(ledger: ledger, catalog: catalog, covers: covers, reauthorize: reauthorize?.perform,
                              prefilledModel: prepared) { _ in onSaved() }
                    .entryTransition()
            } else {
                ProgressView("读取曲目与资料…").frame(maxWidth: .infinity, maxHeight: .infinity).background(ObiInk.panel)
                    .navigationTitle("添加专辑").navigationBarTitleDisplayMode(.inline)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        DrawerBar {
                            Button("取消") { dismiss() }
                        }
                    }
                    .obiEditPanel()
                .entryTransition()
            }
        }
        .ledgerAnimation(value: prepared != nil)
        .task(id: selection.id) {
            guard prepared == nil else { return }
            let modules = EntryModules(Modules(ledger.tables.modules ?? .object([])))
            let entry = RecordEntryModel(catalog: catalog, modules: modules)
            await entry.prefillCatalogRelease(selection.candidate, details: selection.details, medium: selection.medium)
            if !Task.isCancelled { prepared = entry }
        }
    }
}
