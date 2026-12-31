// DetailDrawer 摘要只展示这张副本的关键字段，金额和待发状态沿用管理页。
import ObiCatalog
import ObiCore
import ObiEntry
import ObiSync
import SwiftUI

struct CopySummaryRows: View {
    let metadata: CopyMetadata
    let model: LedgerModel
    let editPurchase: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let record = metadata.record
        let info = metadata.info
        VStack(spacing: 0) {
            if let text = metadata.catalogPackaging ?? metadata.physicalPackaging {
                let package = packagingDisplay(text)
                row("包装", text == "待核对" ? "包装待核对" : package.name, term: package.term.whenFilled,
                    icon: text == "待核对" ? nil : .packaging(package.kind))
            }
            row("侧标", obiShown(displayCopyRegion(info?.json, legacy: record.pressing), record.obi).whenFilled)
            if recordMedium(info?.json ?? .object([])) == .vinyl {
                row("规格", vinylSpecText(record.vinyl, info?.json))
                row("品相", gradeText(record.vinyl))
            }
            row("唱片编号", metadata.catalogNumber, copy: info?.catalogNumber)
            row("条码", info?.barcode, copy: info?.barcode)
            if LedgerModules(modules: model.tables.modules).acquisition {
                if model.pending.contains(where: {
                    record.id != nil && RecordChanges.purchaseTarget(path: $0.path, fields: $0.fields) == record.id
                }) {
                    CopyPurchaseDetails(record: record, model: model)
                } else {
                    let fields = CopyDetailPresentation.purchaseFields(record, shipments: model.tables.shipments)
                    let price = fields.first?.1
                    if record.price == nil, record.status != .trash, record.revision != nil {
                        Button(action: editPurchase) {
                            HStack {
                                Text("买入").obiType(.caption).foregroundStyle(ObiInk.muted)
                                Spacer()
                                Text("待补")
                                Image(systemName: "chevron.right").obiType(.caption)
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(ObiInk.link).accessibilityLabel("补填买入金额")
                    } else {
                        row("买入", price, term: ShelfPayment(record).converted,
                            date: record.price == nil ? nil : record.date?.whenFilled.map { LedgerDate.day($0) })
                    }
                    row("渠道", record.location)
                }
            }
        }
    }

    @ViewBuilder private func row(_ label: String, _ value: String?, copy: String? = nil, term: String? = nil, date: String? = nil,
                                  icon: ObiGlyph? = nil) -> some View {
        if let value = value?.whenFilled {
            HStack(spacing: 5) {
                Text(label).obiType(.caption).foregroundStyle(ObiInk.muted).layoutPriority(1)
                Spacer(minLength: 8)
                // 辅助功能字号下一行放不下金额、折算和日期，改为逐行。
                let values = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
                    : AnyLayout(HStackLayout(spacing: 5))
                values {
                    if let icon { ObiIcon(icon, 18).foregroundStyle(ObiInk.muted) }
                    Text(value).obiType(.body).multilineTextAlignment(.trailing)
                        .contentTransition(.opacity).modifier(CopyTextMenu(value: copy))
                    if let term { Text(term).obiType(.detail).foregroundStyle(ObiInk.muted) }
                    if let date { Text(size.isAccessibilitySize ? date : "· " + date).obiType(.detail).foregroundStyle(ObiInk.muted) }
                }
                if let copy = copy?.whenFilled {
                    Button {
                        UIPasteboard.general.string = copy
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    } label: {
                        ObiIcon(.web(.copy), 15).frame(width: 24, height: 30)
                    }.foregroundStyle(ObiInk.muted).accessibilityLabel("复制" + label)
                }
            }
            .frame(minHeight: 34)
            .entryTransition()
            Divider()
        }
    }
}
