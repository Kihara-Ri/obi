// 副本详情的列表与编辑入口，对照 web/src/forms/DetailDrawer.tsx。
import ObiCore
import ObiCatalog
import ObiFlow
import ObiSync
import ObiReserve
import ObiTrade
import SwiftUI

struct CopyDetailView: View {
    let id: CopyLink
    let model: LedgerModel
    let covers: CoverLoader?
    var stepShelfCopy: ((Int) -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @State private var edit: CopyEditRoute?
    @State private var managing = false

    private var record: Record? {
        model.tables.record(bytes: id.id).map(Record.init)
    }

    var body: some View {
        let modules = LedgerModules(modules: model.tables.modules)
        let current = record
        ScrollView {
            if let current {
                summary(current, modules: modules)
            } else { ContentUnavailableView("记录不存在", systemImage: "opticaldisc") }
        }
        .background(ObiInk.panel)
        .navigationTitle("专辑详情")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let current, current.revision != nil, current.status != .trash {
                CopyDetailFooter(record: current, ledger: model, route: $edit, onOperationCompleted: { dismiss() }).entryTransition()
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .copyEditor($edit, ledger: model, covers: covers)
        .navigationDestination(isPresented: $managing) {
            CopyManagePage(record: record, model: model, covers: covers)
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
                Text(statusName(record.status, circulation: modules.circulation) ?? "").obiType(.caption)
            }
            if modules.trading && ListingDetails(record).listed {
                Label("已上架", systemImage: "checkmark").labelStyle(ListedPill()).entryTransition()
            }
            if modules.trading, record.status != .trash, let id = record.id, let hold = ReserveLedger(model.snapshot).holds[id] {
                ReserveTag(hold: hold, style: .pill).entryTransition()
            }
            CopySummaryRows(metadata: metadata, model: model) {
                edit = CopyEditRoute(kind: .purchase, record: record)
            }
            CopyDetailPhotos(record: record, model: model, covers: covers)
            if record.note?.whenFilled != nil || record.noteAlbum?.whenFilled != nil {
                Button { managing = true } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            if let note = record.note?.whenFilled { Text("副本  " + note) }
                            if let note = record.noteAlbum?.whenFilled { Text("专辑  " + note) }
                        }.lineLimit(2).obiType(.control).multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "chevron.right").obiType(.caption)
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
                        CopyReleasePage(metadata: metadata)
                    } label: { link("发行资料", icon: "info.circle", verify: verify) }
                }
                Divider()
                // 只整理收藏、没有交易和海外周转时没有流转可看。
                if modules.trading || modules.circulation {
                    let now = CopyHistoryPage.entry(CopyHistory(record: record, in: model.snapshot))
                    RouteLink(value: LedgerRoute.history(id)) {
                        link("流转记录", icon: .web(.flow), value: now)
                    }.entryTransition()
                    Divider()
                }
                if modules.trading, let text = ListingText(record) {
                    NavigationLink {
                        CopyListingTextPage(record: model.tables.record(bytes: id.id).map(Record.init))
                    } label: { link("上架文案", icon: .web(.moduleTag), value: text.needsReview ? "待复核" : "") }
                        .entryTransition()
                    Divider()
                }
                Button { managing = true } label: { link("管理", icon: .web(.sliders)) }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func link(_ title: String, icon: ObiGlyph, value: String = "", verify: Bool = false) -> some View {
        HStack(spacing: 14) {
            ObiIcon(icon, 20).foregroundStyle(ObiInk.muted)
            Text(title).obiType(.row, .semibold).fixedSize()
            Text(value).obiType(.caption).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
                .multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing).ledgerAnimation(value: value)
            if verify { Text("未核对").obiType(.caption).foregroundStyle(ObiInk.muted) }
            Image(systemName: "chevron.right").obiType(.caption).foregroundStyle(ObiInk.muted)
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

/// 对勾加实底胶囊，对照 components.css 的 .pill.listed。
private struct ListedPill: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
            .obiType(.detail, .semibold).foregroundStyle(ObiInk.panel)
            .padding(.horizontal, 9).padding(.vertical, 4).background(ObiInk.green, in: .capsule)
    }
}

extension View {
    func copyDetails(model: LedgerModel, covers: CoverLoader?) -> some View {
        navigationDestination(for: CopyLink.self) { id in
            CopyDetailView(id: id, model: model, covers: covers).pushedPage()
        }
        .navigationDestination(for: LedgerRoute.self) { route in
            Group {
                switch route {
                case .history(let copy):
                    CopyHistoryPage(record: model.tables.record(bytes: copy.id).map(Record.init), model: model, covers: covers)
                case .shipment(let id, let focus): ShipmentDetailView(id: id, ledger: model, covers: covers, focus: focus)
                case .sale(let id): RollbackSaleView(id: id, ledger: model, covers: covers)
                case .trash: TrashView(ledger: model).environment(\.coverLoader, covers)
                case .lookup(let text): LookupRootView(model: model, covers: covers, initialInput: text)
                }
            }.pushedPage()
        }
        .artistDestination(model: model, covers: covers)
        .lookupVerificationDestination(model: model, covers: covers)
    }
}
