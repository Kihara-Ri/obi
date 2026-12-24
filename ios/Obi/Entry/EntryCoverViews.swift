// 已确认版本的头部、封面候选和换封面按钮，对照 web/src/forms/record/CoverPanel.tsx 与 components/ReleaseCandidateCard/ReleaseSummary.tsx。
import ObiCore
import ObiEntry
import SwiftUI

/// 封面、专辑名、艺人和资料来源。
struct EntryConfirmedHead: View {
    let model: RecordEntryModel
    let covers: CoverLoader?
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var side = 76.0

    private var draft: RecordDraft { model.draft }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            art
            VStack(alignment: .leading, spacing: 2) {
                Text(draft.title.whenFilled ?? "未命名专辑").obiType(.page, .semibold).foregroundStyle(ObiInk.text)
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

/// 封面候选。多于一张先收成一叠。
struct EntryCoverChoices: View {
    let candidates: [CoverChoice]
    @Binding var expanded: Bool
    let busy: Bool
    let pick: (String) -> Void
    @ScaledMetric(relativeTo: .body) private var side = 56.0

    var body: some View {
        if candidates.count > 1 {
            ObiFold(open: $expanded) {
                HStack(spacing: 12) {
                    HStack(spacing: -24) {
                        ForEach(candidates.prefix(5)) { EntryThumbnail(url: $0.thumbnail, side: 44) }
                    }
                    .accessibilityHidden(true)
                    Text(expanded ? "收起候选" : "\(candidates.count) 张候选，点开选择")
                        .obiType(.control).foregroundStyle(ObiInk.text).contentTransition(.opacity)
                }
            } content: { rows }
                .padding(.horizontal, 12).padding(.vertical, 8).obiPanel()
        } else { rows }
    }

    private var rows: some View {
        VStack(spacing: 8) {
            ForEach(candidates) { cover in
                Button { pick(cover.id) } label: {
                    HStack(spacing: 12) {
                        EntryThumbnail(url: cover.thumbnail, side: side)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cover.title).obiType(.album, .semibold).foregroundStyle(ObiInk.text).lineLimit(2)
                            Text(cover.subtitle).obiType(.caption).foregroundStyle(ObiInk.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("使用").obiType(.filter, .semibold).foregroundStyle(ObiInk.black)
                            .padding(.horizontal, 12).padding(.vertical, 6).background(ObiInk.yellow, in: Capsule())
                    }
                    .padding(8).obiPanel().contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(busy).entryTransition()
            }
        }
    }
}

/// 状态行右侧的小按钮，open 有值时带展开箭头。
struct EntryBarButton: View {
    let title: String
    var open: Bool? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                if let open { ObiFoldMark(open: open) }
            }
            .obiType(.filter, .medium).foregroundStyle(ObiInk.text)
            .padding(.horizontal, 10).frame(minHeight: 34)
            .obiPanel().contentShape(Rectangle())
        }
        .buttonStyle(.plain).fixedSize()
        .accessibilityValue(open.map { $0 ? "已展开" : "已收起" } ?? "")
        .ledgerAnimation(value: open)
    }
}
