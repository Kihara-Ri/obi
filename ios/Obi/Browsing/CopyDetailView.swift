// 以副本 ID 从最新副本读取发行、实物、买入和备注，详情可随同步重绘。
import ObiCore
import ObiSync
import SwiftUI

struct CopyDetailView: View {
    let id: CopyLink
    let model: LedgerModel
    let covers: CoverLoader?

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var coverSide = 96
    @ScaledMetric(relativeTo: .body) private var photoSide = 72

    var body: some View {
        let record = model.snapshot.records.lazy.map(Record.init)
            .first { $0.id.map(CopyLink.init) == id }
        let modules = LedgerModules(model.snapshot)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(alignment: .top))
        List {
            if let record {
                let metadata = CopyMetadata(record)
                layout {
                    ArtworkView(source: record.cover.map(ArtworkReference.cover), label: "封面",
                                loader: covers, lastSynced: model.lastSynced, side: coverSide)
                    VStack(alignment: .leading) {
                        Text(record.title?.whenFilled ?? "未命名专辑").font(.title2.bold())
                        if let artist = record.artist?.whenFilled { Text(artist).foregroundStyle(.secondary) }
                    }
                }

                DetailFields(title: "发行资料", fields: releaseFields(metadata))
                DetailFields(title: "实物信息", fields: [
                    ("地区", metadata.region), ("包装", metadata.physicalPackaging), ("侧标", record.obi),
                    ("版次", metadata.info?.edition), ("版本说明", record.version),
                    ("编号", record.label), ("存放位置", record.storage)
                ])
                if modules.acquisition {
                    DetailFields(title: "买入", fields: purchaseFields(record))
                }
                DetailFields(title: "状态", fields: [
                    ("状态", statusName(record.status, circulation: modules.circulation)),
                    ("上架", modules.trading ? record.listed.map { $0 ? "已上架" : "未上架" } : nil)
                ])
                RecordTradeSection(record: record)
                photos(record)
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
        .refreshable { await model.refresh() }
        .ledgerAnimation(value: record)
        .ledgerAnimation(value: modules)
        .ledgerAnimation(value: typeSize)
    }

    @ViewBuilder private func photos(_ record: Record) -> some View {
        if let rawID = record.id, let count = record.photoCount, count > 0 {
            Section("实物照片") {
                ScrollView(.horizontal) {
                    LazyHStack {
                        ForEach(0..<count, id: \.self) { index in
                            ArtworkView(source: .photo(recordID: rawID, index: index, revision: record.photoRevision ?? 0),
                                        label: "实物照片 \(index + 1)", loader: covers,
                                        lastSynced: model.lastSynced, side: photoSide)
                        }
                    }
                }
            }
        }
    }

    private func releaseFields(_ metadata: CopyMetadata) -> [(String, String?)] {
        let info = metadata.info
        let physical = !metadata.isDigitalReference
        return [
            (physical ? "来源" : "数字参考", metadata.sourceName),
            ("实体版本", !physical || info?.pendingRelease == "1" ? "待核对" : nil),
            ("发行日期", physical ? info?.releaseDate : nil),
            ("厂牌", physical ? info?.label : nil),
            ("唱片编号", metadata.catalogNumber),
            (info?.barcodeConfirmedByUser == "1" ? "条码（用户确认）" : "条码", info?.barcode),
            ("包装", metadata.catalogPackaging),
            ("介质", info?.format), ("碟数", physical ? info?.discCount : nil),
            ("内圈刻码", info?.matrix), ("附件与特典", info?.extras),
            ("照片可见情况", info?.observations)
        ]
    }

    private func purchaseFields(_ record: Record) -> [(String, String?)] {
        let currency = record.currency ?? .cny
        let postage = record.buyPostage.flatMap { $0.decimal > 0 ? $0 : nil }
        let coupon = record.coupon.flatMap { $0.decimal > 0 ? $0 : nil }
        let paid = record.price.flatMap { price in
            (postage != nil || coupon != nil)
                ? formatAmount(price.decimal + (postage?.decimal ?? 0) - (coupon?.decimal ?? 0), currency: currency)
                : nil
        }
        let rate = Money(json: record.json["rate"]).map { "100 円 = " + $0.formatted(as: .cny) }
        return [
            ("金额", record.price?.formatted(as: currency) ?? "待补"),
            ("买入运费", postage?.formatted(as: currency)),
            ("优惠", coupon.map { "−" + $0.formatted(as: currency) }),
            ("实付", paid),
            ("日期", record.date?.whenFilled ?? "待补"),
            ("渠道", record.location?.whenFilled ?? "—"),
            ("当日汇率", currency == .jpy ? rate : nil),
            ("额外费用", record.fees.flatMap { $0.decimal != 0 ? $0.formatted(as: .cny) : nil } ?? "—"),
            ("折合成本", record.cost?.formatted(as: .cny) ?? "待补")
        ]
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

private struct DetailFields: View {
    let title: String
    let fields: [(String, String?)]

    private struct Field: Identifiable, Equatable {
        let id: String
        let value: String
    }

    var body: some View {
        let rows = fields.compactMap { name, value in value?.whenFilled.map { Field(id: name, value: $0) } }
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows) { row in
                    LabeledContent {
                        Text(row.value).contentTransition(.opacity)
                    } label: {
                        Text(row.id)
                    }
                    .ledgerAnimation(value: row)
                }
            }
        }
    }
}

extension View {
    func copyDetails(model: LedgerModel, covers: CoverLoader?) -> some View {
        navigationDestination(for: CopyLink.self) { id in
            CopyDetailView(id: id, model: model, covers: covers)
        }
    }
}
