// 发行资料页：身份、规格、曲目三块，空字段整行隐藏，对照 web/src/forms/detail/{ReleasePage,Rows}.tsx。
import ObiCatalog
import ObiCore
import ObiEntry
import SwiftUI

struct CopyReleasePage: View {
    let metadata: CopyMetadata

    private var info: ReleaseInfo? { metadata.info }
    private var reference: Bool { metadata.isDigitalReference }

    var body: some View {
        let discs = info?.trackDiscs ?? []
        ObiDetailPage(title: "发行资料") {
            ObiSection("身份", icon: "barcode") {
                ObiRows {
                    source
                    entity
                    ForEach(identity) { ReleaseRow(field: $0) }
                }
            }
            if !specs.isEmpty {
                ObiSection("规格", icon: "opticaldisc") { ObiRows { ForEach(specs) { ReleaseRow(field: $0) } } }.entryTransition()
            }
            if !discs.isEmpty { CopyTracklist(discs: discs, reference: reference).padding(.top, 4).entryTransition() }
        }
        .toolbar(.hidden, for: .tabBar)
        .ledgerAnimation(value: metadata.record)
    }

    @ViewBuilder private var source: some View {
        let label = reference ? "数字参考" : "来源"
        if info?.unofficial != "1", let url = CopyDetailPresentation.sourceURL(info?.json) {
            LabeledContent(label) {
                Link(destination: url) { Text(sourceName(info?.json) + " ↗").foregroundStyle(ObiInk.link) }.buttonStyle(.borderless)
            }
        } else if let name = metadata.sourceName { LabeledContent(label, value: name) }
    }

    @ViewBuilder private var entity: some View {
        if LookupOwnership.needsVerification(metadata.record), let id = metadata.record.id {
            NavigationLink(value: LookupRoute.verify(recordID: id)) {
                LabeledContent("实体版本") { Text("待核对 · 去查询").foregroundStyle(ObiInk.link) }
            }
            .buttonStyle(.plain).accessibilityLabel("实体版本待核对，去查询")
        } else if reference || info?.pendingRelease == "1" { LabeledContent("实体版本", value: "待核对") }
    }

    private var identity: [ReleaseField] {
        let override = info?.countryOverride?.whenFilled
        let catalog = reference ? "" : regionCode(info?.country)
        let code = override ?? catalog
        let conflict = override != nil && !catalog.isEmpty && code != catalog && code != "XU"
        let region = !code.isEmpty ? regionOption(code) : undeterminedRegion(info?.json).whenFilled
            ?? displayCopyRegion(info?.json, legacy: metadata.record.pressing).whenFilled ?? "地区待核对"
        return ReleaseField.list([
            (override != nil ? "地区（手动补录）" : "地区", region, nil),
            ("资料库地区", conflict ? regionOption(catalog) : nil, nil),
            ("历史地区（未核对）", catalog.isEmpty ? info?.country : nil, nil),
            ("发行日期", reference ? nil : info?.releaseDate.map(LedgerDate.release), nil),
            ("厂牌", reference ? nil : info?.label, nil),
            ("唱片编号", metadata.catalogNumber, info?.catalogNumber),
            (info?.barcodeConfirmedByUser == "1" ? "条码（用户确认）" : "条码", info?.barcode, info?.barcode),
        ])
    }

    private var specs: [ReleaseField] {
        ReleaseField.list([
            ("包装", info?.packaging?.whenFilled.map { packagingDisplay($0).name } ?? metadata.physicalPackaging, nil),
            ("版次", info?.edition, nil),
            ("介质", info?.format, nil),
            ("碟数", reference ? nil : info?.discCount, nil),
            ("内圈刻码", info?.matrix, info?.matrix),
            ("附件与特典", info?.extras, nil),
            ("照片可见情况", info?.observations, nil),
        ])
    }
}

private struct ReleaseField: Identifiable, Equatable {
    let id: String
    let value: String
    let copy: String?

    static func list(_ fields: [(String, String?, String?)]) -> [Self] {
        fields.compactMap { name, value, copy in value?.whenFilled.map { Self(id: name, value: $0, copy: copy?.whenFilled) } }
    }
}

private struct ReleaseRow: View {
    let field: ReleaseField
    @State private var copied = 0

    var body: some View {
        LabeledContent(field.id) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(field.value).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                if let copy = field.copy {
                    Button { UIPasteboard.general.string = copy; copied += 1 } label: {
                        Image(systemName: copied > 0 ? "checkmark" : "doc.on.doc").obiType(.caption).foregroundStyle(ObiInk.muted)
                            .contentTransition(.symbolEffect(.replace))
                            .padding(6).contentShape(Rectangle()).padding(-6)
                    }
                    .buttonStyle(.plain).accessibilityLabel("复制" + field.id)
                }
            }
        }
        .modifier(CopyTextMenu(value: field.copy))
        .sensoryFeedback(.success, trigger: copied)
        .task(id: copied) {
            guard copied > 0, (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
            withAnimation(LedgerMotion.layout) { copied = 0 }
        }
        .ledgerAnimation(value: field)
        .ledgerAnimation(value: copied > 0)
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
