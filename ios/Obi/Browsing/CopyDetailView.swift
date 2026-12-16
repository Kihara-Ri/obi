// 副本详情的列表与编辑入口，对照 web/src/forms/DetailDrawer.tsx。
import ObiCore
import ObiCatalog
import ObiFlow
import ObiSync
import SwiftUI

struct CopyDetailView: View {
    let id: CopyLink
    let model: LedgerModel
    let covers: CoverLoader?
    var stepShelfCopy: ((Int) -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var edit: CopyEditRoute?

    @State private var manageEdit: CopyEditRoute?
    @State private var managing = false

    private var record: Record? {
        model.snapshot.records.lazy.map(Record.init).first { $0.id.map(CopyLink.init) == id }
    }

    var body: some View {
        let modules = LedgerModules(model.snapshot)
        let current = record
        ScrollView {
            if let current {
                summary(current, modules: modules)
            } else { ContentUnavailableView("记录不存在", systemImage: "opticaldisc") }
        }
        .navigationTitle("专辑详情")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let current, current.revision != nil, current.status != .trash {
                CopyDetailFooter(record: current, ledger: model, route: $edit).entryTransition()
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .copyEditor($edit, ledger: model, covers: covers)
        .navigationDestination(isPresented: $managing) {
            List {
                if let record {
                    if record.revision != nil {
                        ForEach(CopyEditKind.menu(acquisition: modules.acquisition)) { kind in
                            Button(kind.rawValue) { manageEdit = CopyEditRoute(kind: kind, record: record) }
                        }
                    }
                    CopyPhysicalFields(metadata: CopyMetadata(record))
                    if modules.acquisition { CopyPurchaseDetails(record: record, model: model) }
                    DetailFields(title: "状态", fields: [
                        ("状态", statusName(record.status, circulation: modules.circulation))
                    ])
                    RecordTradeSection(record: record)
                    RecordListingSection(record: record)
                    DetailFields(title: "备注", fields: [
                        ("这张副本", record.note), ("这张专辑（所有副本共享）", record.noteAlbum)
                    ])
                    RecordFlowSection(record: record).flowContext(model, covers: covers)
                }
            }.navigationTitle("管理").navigationBarTitleDisplayMode(.inline)
            .copyEditor($manageEdit, ledger: model, covers: covers)
        }
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: current)
        .ledgerAnimation(value: model.pending)
        .ledgerAnimation(value: modules)
        .ledgerAnimation(value: typeSize)
    }

    private func summary(_ record: Record, modules: LedgerModules) -> some View {
        let metadata = CopyMetadata(record)
        let verify = LookupOwnership.needsVerification(record)
        return VStack(alignment: .leading, spacing: 10) {
            CopyDetailHeader(record: record, model: model, covers: covers)
                .modifier(ShelfSwipeHeader(step: stepShelfCopy))
            if let id = record.id { CopyEditQueue(id: id, model: model) }
            if record.status != .domestic && record.status != .overseas {
                Text(statusName(record.status, circulation: modules.circulation) ?? "").font(.caption)
            }
            if modules.trading && ListingDetails(record).listed { Text("已上架").font(.caption) }
            CopySummaryRows(metadata: metadata, model: model)
            CopyDetailPhotos(record: record, model: model, covers: covers, trading: modules.trading)
            if record.note?.whenFilled != nil || record.noteAlbum?.whenFilled != nil {
                Button { managing = true } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            if let note = record.note?.whenFilled { Text("副本  " + note) }
                            if let note = record.noteAlbum?.whenFilled { Text("专辑  " + note) }
                        }.lineLimit(2).font(.footnote).multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }.padding(12).background(DrawerPalette.surface, in: .rect(cornerRadius: 10))
                }.accessibilityLabel("查看备注全文")
            }
            VStack(spacing: 0) {
                if verify, !metadata.isDigitalReference, let id = record.id {
                    NavigationLink(value: LookupRoute.verify(recordID: id)) {
                        link("发行资料", icon: "info.circle", verify: true)
                    }
                } else {
                    NavigationLink {
                        List { CopyReleaseFields(metadata: metadata) }
                            .navigationTitle("发行资料").navigationBarTitleDisplayMode(.inline)
                    } label: { link("发行资料", icon: "info.circle", verify: verify) }
                }
                Divider()
                if let shipment = ShipmentReadModel(snapshot: model.snapshot).shipment(for: record),
                   let id = shipment.id {
                    let info = ShipmentPresentation(shipment)
                    NavigationLink {
                        ShipmentDetailView(id: id, ledger: model, covers: covers)
                    } label: { link(info.entryTitle + "  " + (info.entryDate ?? ""), icon: "shippingbox") }
                    Divider()
                }
                Button { managing = true } label: { link("管理", icon: "slider.horizontal.3") }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func link(_ title: String, icon: String, verify: Bool = false) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).foregroundStyle(.secondary)
            Text(title).font(.subheadline.bold())
            Spacer()
            if verify { Text("未核对").font(.caption).foregroundStyle(.secondary) }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }
        .frame(minHeight: 50).contentShape(Rectangle())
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
