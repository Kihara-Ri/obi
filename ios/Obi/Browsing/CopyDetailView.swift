// 副本详情的列表与编辑入口，对照 web/src/forms/DetailDrawer.tsx。
import ObiCore
import ObiSync
import SwiftUI

struct CopyDetailView: View {
    let id: CopyLink
    let model: LedgerModel
    let covers: CoverLoader?

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var edit: CopyEditRoute?

    var body: some View {
        let record = model.snapshot.records.lazy.map(Record.init)
            .first { $0.id.map(CopyLink.init) == id }
        let modules = LedgerModules(model.snapshot)
        List {
            if let record {
                let metadata = CopyMetadata(record)
                CopyDetailHeader(record: record, model: model, covers: covers)
                if let id = record.id { CopyEditQueue(id: id, model: model) }
                CopyReleaseFields(metadata: metadata)
                CopyPhysicalFields(metadata: metadata)
                if modules.acquisition {
                    CopyPurchaseDetails(record: record, model: model)
                }
                DetailFields(title: "状态", fields: [
                    ("状态", statusName(record.status, circulation: modules.circulation))
                ])
                RecordTradeSection(record: record)
                RecordListingSection(record: record)
                CopyDetailPhotos(record: record, model: model, covers: covers, trading: modules.trading)
                DetailFields(title: "备注", fields: [
                    ("这张副本", record.note), ("这张专辑（所有副本共享）", record.noteAlbum)
                ])
                RecordFlowSection(record: record).flowContext(model, covers: covers)
            } else {
                ContentUnavailableView("记录不存在", systemImage: "opticaldisc")
            }
        }
        .navigationTitle("专辑详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let record, record.revision != nil {
                CopyEditToolbar(record: record, acquire: modules.acquisition, route: $edit)
            }
        }
        .sheet(item: $edit) { route in
            CopyEditSheet(route: route, ledger: model, covers: covers)
        }
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: model.pending)
        .ledgerAnimation(value: modules)
        .ledgerAnimation(value: typeSize)
    }

    private func statusName(_ status: RecordStatus?, circulation: Bool) -> String? {
        switch status {
        case .domestic: circulation ? "国内库存" : "收藏中"
        case .overseas: circulation ? "海外库存" : "收藏中"
        case .transit: "海外在途"
        case .shipping: "售出中"
        case .sold: "已售出"
        case .trash: "回收站"
        case .other(let original): original
        case nil: nil
        }
    }
}

extension View {
    func copyDetails(model: LedgerModel, covers: CoverLoader?) -> some View {
        navigationDestination(for: CopyLink.self) { id in
            CopyDetailView(id: id, model: model, covers: covers)
        }
        .artistDestination(model: model, covers: covers)
        .lookupVerificationDestination(model: model, covers: covers)
    }
}
