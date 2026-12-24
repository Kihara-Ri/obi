// 条目表单的头部：一张专辑、状态和版本标签，下面整行复制检索词。对照 web/src/forms/{ReserveItemHead,ReserveCopyQuery}.tsx。
import ObiCore
import ObiReserve
import SwiftUI
import UIKit

struct ReserveItemHead: View {
    let target: ReserveTarget
    let record: Record?
    let covers: CoverLoader?
    let lastSynced: Date?
    let showsCost: Bool

    private var item: ReserveItem { target.item }
    private var title: String { record?.title?.whenFilled ?? ReservePresentation.rowTitle(item) }
    private var artist: String { record.map { $0.artist ?? "" } ?? (item.title.isEmpty ? "" : item.artist) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ExpandableArtwork(source: record?.cover.map(ArtworkReference.cover), loader: covers, lastSynced: lastSynced,
                              catalogSources: item.coverSources, title: title,
                              found: item.status == .found, photoCount: record?.photoCount) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).obiType(.row, .semibold).foregroundStyle(ObiInk.text)
                    let detail = [artist, record == nil ? item.year ?? "" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !detail.isEmpty { Text(detail).obiType(.control).foregroundStyle(ObiInk.muted).entryTransition() }
                    TagLines(gap: 5, centered: true) { badges }.padding(.top, 4)
                }
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !(record?.title ?? item.title).isEmpty {
                ReserveCopyQuery(text: ReserveRules.query(title: record?.title ?? item.title, artist: record?.artist ?? item.artist))
            }
        }
        .ledgerAnimation(value: record)
    }

    @ViewBuilder private var badges: some View {
        ReserveBadge(text: ReservePresentation.status(target, record: record), icon: icon,
                     tone: item.status == .wanted ? .plain : .done)
        if let record {
            ForEach(ShelfLabels(record).tags, id: \.self) { ReserveBadge(text: $0) }
            if showsCost {
                ReserveBadge(text: record.cost?.formatted(as: .cny) ?? "成本待补", tone: .money)
                    .accessibilityLabel(record.cost.map { "成本 \($0.formatted(as: .cny))" } ?? "成本待补")
            }
        } else if item.status == .wanted, item.albumID?.isEmpty == false {
            ReserveBadge(text: "到手扫码", icon: "barcode.viewfinder", tone: .unset)
                .accessibilityLabel("版本等买到后扫条码确定")
        }
    }

    private var icon: ObiGlyph {
        if item.isLocked { return .web(.box) }
        if record?.status == .transit { return .web(.navTransit) }
        return item.status == .wanted ? "magnifyingglass" : "checkmark"
    }
}

/// 点整行复制，去各平台找货用。复制后边框转黄、圆钮换成绿勾，稍后还原。
struct ReserveCopyQuery: View {
    let text: String
    @State private var copied = 0
    @State private var active = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            active = true
            copied += 1
            AccessibilityNotification.Announcement("已复制").post()
        } label: {
            HStack(spacing: 12) {
                Text(text).obiType(.body, .medium).foregroundStyle(ObiInk.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ObiIcon(active ? "checkmark" : .web(.copy), 18)
                    .foregroundStyle(active ? ObiInk.green : ObiInk.black)
                    .frame(width: 40, height: 40)
                    .background(ObiInk.yellow.opacity(active ? 0 : 1), in: Circle())
            }
            .padding(.leading, 14).padding([.trailing, .vertical], 8)
            .background(active ? ObiInk.yellow.opacity(0.12) : ObiInk.page, in: .rect(cornerRadius: WebMetric.smallRadius))
            .overlay {
                RoundedRectangle(cornerRadius: WebMetric.smallRadius)
                    .strokeBorder(active ? ObiInk.yellow : ObiInk.line, lineWidth: active ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("复制检索词：\(text)")
        .accessibilityValue(active ? "已复制" : "")
        .sensoryFeedback(.success, trigger: copied)
        .ledgerAnimation(value: active)
        .task(id: copied) {
            guard copied > 0 else { return }
            do { try await Task.sleep(for: .milliseconds(1600)); active = false }
            catch { return }
        }
    }
}
