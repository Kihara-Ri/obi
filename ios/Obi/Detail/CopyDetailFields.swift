// 发行资料、实物与可复制行，对照 web/src/forms/detail/{ReleasePage,Rows}.tsx 和 DetailDrawer.tsx。
import ObiCatalog
import ObiCore
import ObiEntry
import SwiftUI

struct CopyReleaseFields: View {
    let metadata: CopyMetadata

    var body: some View {
        let info = metadata.info
        let physical = !metadata.isDigitalReference
        let sourceLabel = physical ? "来源" : "数字参考"
        let source = info?.unofficial == "1" ? nil : CopyDetailPresentation.sourceURL(info?.json)
        let barcodeLabel = info?.barcodeConfirmedByUser == "1" ? "条码（用户确认）" : "条码"
        let canVerify = LookupOwnership.needsVerification(metadata.record)
        DetailFields(title: "发行资料", fields: [
            (sourceLabel, source == nil ? metadata.sourceName : nil),
            ("实体版本", !canVerify && (!physical || info?.pendingRelease == "1") ? "待核对" : nil),
            ("发行日期", physical ? info?.releaseDate : nil),
            ("厂牌", physical ? info?.label : nil),
            ("唱片编号", metadata.catalogNumber),
            (barcodeLabel, info?.barcode),
            ("包装", metadata.catalogPackaging),
            ("介质", info?.format), ("碟数", physical ? info?.discCount : nil),
            ("内圈刻码", info?.matrix), ("附件与特典", info?.extras),
            ("照片可见情况", info?.observations),
        ], copies: [
            "唱片编号": info?.catalogNumber, barcodeLabel: info?.barcode, "内圈刻码": info?.matrix,
        ]) {
            if let source {
                CopyReleaseSourceRow(label: sourceLabel, name: sourceName(info?.json), destination: source)
                    .entryTransition()
            }
            if canVerify, let id = metadata.record.id {
                NavigationLink(value: LookupRoute.verify(recordID: id)) {
                    LabeledContent("实体版本", value: "待核对 · 去核对")
                }
                .accessibilityLabel("实体版本待核对，去核对")
                .entryTransition()
            }
        }
        let discs = info?.trackDiscs ?? []
        if !discs.isEmpty {
            CopyTracklist(discs: discs, reference: !physical)
                .entryTransition()
        }
    }
}

private struct CopyReleaseSourceRow: View {
    let label: String
    let name: String
    let destination: URL

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).layoutPriority(1)
            Link(destination: destination) {
                HStack(spacing: 4) {
                    Text(name)
                    Image(systemName: "arrow.up.right")
                        .font(.caption)
                        .fixedSize()
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.borderless)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
    }
}

struct CopyPhysicalFields: View {
    let metadata: CopyMetadata

    var body: some View {
        let record = metadata.record
        let spec = recordMedium(metadata.info?.json ?? .object([])) == .vinyl
        DetailFields(title: "实物信息", fields: [
            ("地区", metadata.region), ("包装", metadata.physicalPackaging), ("侧标", record.obi),
            ("规格", spec ? vinylSpecText(record.vinyl, metadata.info?.json) : nil),
            ("品相", spec ? gradeText(record.vinyl) : nil),
            ("版次", metadata.info?.edition), ("版本说明", record.version),
            ("编号", record.label), ("存放位置", record.storage),
        ])
    }
}

struct DetailFields<Intro: View>: View {
    let title: String
    let fields: [(String, String?)]
    var copies: [String: String?] = [:]
    var showEmpty = true
    @ViewBuilder let intro: () -> Intro

    var body: some View {
        let rows = fields.compactMap { name, value in value?.whenFilled.map { Field(id: name, value: $0) } }
        if !rows.isEmpty || showEmpty {
            Section(title) {
                intro()
                ForEach(rows) { row in
                    LabeledContent {
                        Text(row.value).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                    } label: {
                        Text(row.id)
                    }
                    .modifier(CopyTextMenu(value: copies[row.id] ?? nil))
                    .entryTransition()
                    .ledgerAnimation(value: row)
                }
            }
        }
    }

    private struct Field: Identifiable, Equatable {
        let id: String
        let value: String
    }
}

extension DetailFields where Intro == EmptyView {
    init(title: String, fields: [(String, String?)]) {
        self.init(title: title, fields: fields, showEmpty: false) { EmptyView() }
    }
}

struct CopyTextMenu: ViewModifier {
    let value: String?

    func body(content: Content) -> some View {
        if let value, !value.isEmpty {
            content.contextMenu {
                Button("拷贝", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = value
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            }
        } else { content }
    }
}
