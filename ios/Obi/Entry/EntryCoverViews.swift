// 已确认版本的头部和封面候选网格，对照 web/src/forms/record/CoverPanel.tsx 与 components/ReleaseCandidateCard/ReleaseSummary.tsx。
import ObiCore
import ObiEntry
import SwiftUI

/// 封面、专辑名、艺人和资料来源。
struct EntryConfirmedHead: View {
    let model: RecordEntryModel
    let covers: CoverLoader?
    /// 点封面换图。
    let changeCover: () -> Void
    /// 有值时标题右侧出现「更正资料」，值是展开状态。
    var fixing: Bool? = nil
    var toggleFix: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var side = 76.0

    private var draft: RecordDraft { model.draft }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button { ObiHaptics.tick(); changeCover() } label: {
                art.allowsHitTesting(false)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "pencil").obiType(.caption).foregroundStyle(ObiInk.text)
                            .padding(4).background(ObiInk.panel, in: .circle).padding(3).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("换封面")
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(draft.title.whenFilled ?? "未命名专辑").obiType(.page, .semibold).foregroundStyle(ObiInk.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let fixing {
                        Button { ObiHaptics.tick(); toggleFix() } label: {
                            HStack(spacing: 4) { Text("更正资料"); ObiFoldMark(open: fixing) }
                                .obiType(.filter, .medium).foregroundStyle(ObiInk.text)
                                .fixedSize().frame(minHeight: 34).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityValue(fixing ? "已展开" : "已收起")
                    }
                }
                if !draft.artist.isEmpty { Text(draft.artist).obiType(.body).foregroundStyle(ObiInk.muted) }
                source.obiType(.caption, .semibold).foregroundStyle(ObiInk.muted)
            }
            .contentTransition(.opacity).frame(maxWidth: .infinity, alignment: .leading)
        }
        .ledgerAnimation(value: draft.cover)
        .ledgerAnimation(value: draft.title)
        .ledgerAnimation(value: draft.artist)
    }

    @ViewBuilder private var source: some View {
        if let url = model.selectedReleaseURL {
            entrySourceLink((sourceName(draft.releaseInfo), url)).buttonStyle(.borderless)
        } else if let kind = model.entryKind {
            Text(kind.label)
        }
    }

    private var art: some View {
        Group {
            if let inline {
                Image(uiImage: inline).resizable().scaledToFill().frame(width: side, height: side)
                    .clipShape(.rect(cornerRadius: 8)).accessibilityLabel("封面").entryTransition()
            } else {
                ArtworkView(source: draft.cover.map(ArtworkReference.cover), label: "封面",
                            loader: covers, lastSynced: nil, side: side).entryTransition()
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let origin {
                Text(origin).obiType(.tag, .semibold).foregroundStyle(ObiInk.text)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(ObiInk.surface3.opacity(0.92), in: .rect(cornerRadius: 4)).padding(2)
                    .accessibilityLabel("封面来源：" + origin).entryTransition()
            }
        }
    }

    private var inline: UIImage? {
        let prefix = "data:image/jpeg;base64,"
        guard let cover = draft.cover, cover.hasPrefix(prefix),
              let data = Data(base64Encoded: String(cover.dropFirst(prefix.count))) else { return nil }
        return UIImage(data: data)
    }

    private var origin: String? {
        let provider = draft.coverSource?["provider"]?.stringValue ?? ""
        if provider == "upload" { return "上传" }
        if provider.localizedCaseInsensitiveContains("iTunes") { return "iTunes" }
        if provider.contains("此版本") { return "此版本" }
        if provider.contains("Cover Art Archive") { return "同专辑" }
        if provider.contains("Deezer") || provider.contains("Bandcamp") { return "资料库" }
        return nil
    }
}

/// 查到的封面三列铺开，点一张使用。
struct EntryCoverGrid: View {
    let candidates: [CoverChoice]
    let busy: Bool
    let pick: (String) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 3), spacing: 8) {
            ForEach(candidates) { cover in
                Button { ObiHaptics.tick(); pick(cover.id) } label: {
                    VStack(spacing: 4) {
                        Color.clear.aspectRatio(1, contentMode: .fit)
                            .overlay { GeometryReader { EntryThumbnail(url: cover.thumbnail, side: $0.size.width) } }
                        Text(origin(cover)).obiType(.caption).foregroundStyle(ObiInk.muted).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(busy).entryTransition()
                .accessibilityLabel("使用封面：\(cover.title) \(cover.subtitle)")
            }
        }
    }

    private func origin(_ cover: CoverChoice) -> String {
        if cover.id.hasPrefix("CAAR-") { return "此版本" }
        if cover.subtitle.localizedCaseInsensitiveContains("iTunes") { return "iTunes" }
        return cover.subtitle.components(separatedBy: " · ").last?.whenFilled ?? "同专辑"
    }
}
