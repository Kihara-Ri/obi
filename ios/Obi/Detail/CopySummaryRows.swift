// DetailDrawer 摘要只展示这张副本的关键字段，金额和待发状态沿用管理页。
import ObiCatalog
import ObiCore
import ObiEntry
import ObiSync
import SwiftUI

struct CopySummaryRows: View {
    let metadata: CopyMetadata
    let model: LedgerModel

    var body: some View {
        let record = metadata.record
        let info = metadata.info
        VStack(spacing: 0) {
            if let text = metadata.catalogPackaging ?? metadata.physicalPackaging {
                let package = packagingDisplay(text)
                row("包装", text == "待核对" ? "包装待核对" : package.name, term: package.term.whenFilled)
            }
            row("侧标", record.obi)
            if recordMedium(info?.json ?? .object([])) == .vinyl {
                row("规格", vinylSpecText(record.vinyl, info?.json))
                row("品相", gradeText(record.vinyl))
            }
            row("唱片编号", metadata.catalogNumber, copy: info?.catalogNumber)
            row("条码", info?.barcode, copy: info?.barcode)
            if LedgerModules(model.snapshot).acquisition {
                if model.pending.contains(where: {
                    record.id != nil && RecordChanges.purchaseTarget(path: $0.path, body: $0.body) == record.id
                }) {
                    CopyPurchaseDetails(record: record, model: model)
                } else {
                    let fields = CopyDetailPresentation.purchaseFields(record, shipments: model.snapshot.shipments)
                    let price = fields.first { $0.0 == "实付" }?.1 ?? fields.first { $0.0 == "金额" }?.1
                    row("买入", price, term: approximation, date: record.price == nil ? nil : record.date?.whenFilled)
                    row("渠道", record.location)
                }
            }
        }
    }

    private var approximation: String? {
        let record = metadata.record
        guard record.currency == .jpy, let price = record.price,
              let rate = Money(json: record.json["rate"]), rate.decimal > 0 else { return nil }
        let paid = price.decimal + (record.buyPostage?.decimal ?? 0) - (record.coupon?.decimal ?? 0)
        return "≈ " + formatAmount(paid * rate.decimal / 100)
    }

    @ViewBuilder private func row(_ label: String, _ value: String?, copy: String? = nil, term: String? = nil, date: String? = nil) -> some View {
        if let value = value?.whenFilled {
            HStack(spacing: 5) {
                Text(label).font(.caption).foregroundStyle(.secondary).layoutPriority(1)
                Spacer(minLength: 8)
                Text(value).font(.subheadline).multilineTextAlignment(.trailing)
                    .contentTransition(.opacity).modifier(CopyTextMenu(value: copy))
                if let term { Text(term).font(.caption).foregroundStyle(.secondary) }
                if let date { Text("· " + date).font(.caption).foregroundStyle(.secondary) }
                if let copy = copy?.whenFilled {
                    Button {
                        UIPasteboard.general.string = copy
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    } label: {
                        Image(systemName: "doc.on.doc").font(.caption).frame(width: 24, height: 30)
                    }.foregroundStyle(.secondary).accessibilityLabel("复制" + label)
                }
            }
            .frame(minHeight: 34)
            .entryTransition()
            Divider()
        }
    }
}
