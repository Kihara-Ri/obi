// 将去重后的候选按原位置展开，并区分整组选用和具体地区。
import ObiCore
import ObiEntry
import SwiftUI

struct EntryCandidates: View {
    let model: RecordEntryModel
    let catalog: CatalogService

    var body: some View {
        let group = model.candidateGroup
        let grouped = Set(group.map(\.id))
        ForEach(model.candidates) { candidate in
            if !grouped.contains(candidate.id) {
                card(candidate)
            } else if candidate.id == group.first?.id {
                regionGroup(head: candidate, group: group)
            }
        }
    }

    private func card(_ candidate: ReleaseCandidate) -> some View {
        EntryCandidateDisclosure(candidate: candidate, tag: candidate.id == model.previous?.chosen ? "刚才选的"
                                    : candidate.folded.map { "已合并 \($0 + 1) 条" }, open: model.candidates.count == 1) {
            EntryCandidateDetails(candidate: candidate, catalog: catalog, medium: model.lookupMedium)
            if let code = model.confirmationBarcode(for: candidate) {
                Button("确认条码 \(code) 并选用") { Task { await model.choose(candidate, confirmBarcode: true) } }
                    .buttonStyle(DrawerButton(primary: true))
                Button("只选版本") { Task { await model.choose(candidate) } }.buttonStyle(DrawerButton())
            } else {
                Button(model.choiceLabel(for: candidate)) { Task { await model.choose(candidate) } }
                    .buttonStyle(DrawerButton(primary: true))
            }
        }
        .disabled(model.busy)
    }

    private func regionGroup(head: ReleaseCandidate, group: [ReleaseCandidate]) -> some View {
        let regions = Set(group.map { regionCode($0.releaseInfo["country"]?.stringValue) }.filter { !$0.isEmpty })
        let summary = ReleaseCandidate(head.json.replacingField("releaseInfo", with: mergeGroup(head.releaseInfo, head, group)))
        return EntryCandidateDisclosure(candidate: summary, tag: "\(regions.isEmpty ? group.count : regions.count) 个地区") {
            Button("按同一版保存") { Task { await model.choose(head, group: group) } }
                .buttonStyle(DrawerButton(primary: true))
            Text("看不出地区时选这个，地区记为「未细分」").obiType(.caption).foregroundStyle(ObiInk.muted)
            EntryFoldBox(title: "能看出地区？选具体的一个") {
                VStack(spacing: 8) { ForEach(group) { card($0) } }
            }
        }
        .disabled(model.busy)
    }
}

private struct EntryCandidateDisclosure<Content: View>: View {
    let candidate: ReleaseCandidate
    let tag: String?
    @State var open = false
    @ViewBuilder let content: () -> Content

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var thumbSide = 48.0

    var body: some View {
        ObiFold(open: $open, gap: 12) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                EntryThumbnail(url: URL(string: candidate.coverSmall.whenFilled ?? candidate.cover), side: thumbSide)
                EntryReleaseSummary(title: ReleaseInfo(candidate.releaseInfo).catalogNumber?.whenFilled ?? displayReleaseTitle(candidate.title),
                                    artist: "", info: candidate.releaseInfo,
                                    sources: candidateSources(candidate).joined(separator: " · "), tag: tag)
            }
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                Text([displayReleaseTitle(candidate.title), candidate.artist].filter { !$0.isEmpty }.joined(separator: " · "))
                    .obiType(.control).foregroundStyle(ObiInk.muted)
                EntryReleaseFacts(info: candidate.releaseInfo)
                content()
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .obiPanel(16, fill: ObiInk.track)
    }
}

/// 卡片里再展开一层的带框按钮，如「曲目与版本资料」。
struct EntryFoldBox<Content: View>: View {
    let title: String
    var open: Binding<Bool>? = nil
    @ViewBuilder let content: () -> Content
    @State private var own = false

    var body: some View {
        ObiFold(open: open ?? $own) {
            Text(title).obiType(.control, .medium).foregroundStyle(ObiInk.text)
        } content: { content() }
            .padding(.horizontal, 12).padding(.vertical, 11)
            .obiPanel(fill: ObiInk.panel)
    }
}

private struct EntryCandidateDetails: View {
    let candidate: ReleaseCandidate
    let catalog: CatalogService
    let medium: LookupMedium

    @State private var open = false
    @State private var detail: JSONValue?
    @State private var error: String?

    var body: some View {
        if let url = URL(string: candidate.url), url.scheme == "https" {
            HStack(spacing: 4) {
                Text("资料来源")
                entrySourceLink((sourceOf(candidate.id).label, url)).buttonStyle(.borderless)
            }
            .obiType(.caption).foregroundStyle(ObiInk.muted)
        }
        EntryFoldBox(title: "曲目与版本资料", open: $open) {
            VStack(alignment: .leading, spacing: 6) {
                if detail == nil && error == nil { ProgressView("读取详情中…") }
                if let error { Text(error).foregroundStyle(ObiInk.muted) }
                let info = detail ?? candidate.releaseInfo
                fact("包装", info["packaging"]?.stringValue)
                fact("版次说明", info["edition"]?.stringValue)
                fact("介质", info["format"]?.stringValue)
                if !isDigitalReference(info), let discCount = info["discCount"]?.stringValue {
                    fact("碟数", discCount.whenFilled.map { $0 + " 张" })
                }
                TracklistEntry(info: info)
            }
            .obiType(.control)
        }
        .ledgerAnimation(value: detail)
        .ledgerAnimation(value: error)
        .task(id: open) { await load() }
    }

    private func load() async {
        guard open, detail == nil else { return }
        if candidate.releaseInfo["barcodeConfirmedByUser"]?.stringValue == "1" {
            detail = candidate.releaseInfo
            return
        }
        error = nil
        do {
            let info = try await catalog.releaseDetails(id: candidate.id, medium: medium)
            guard !Task.isCancelled else { return }
            detail = mergeCatalogDetails(candidate.releaseInfo, info)
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription + "（曲目暂不可用，已显示基本资料）"
        }
    }

    @ViewBuilder private func fact(_ label: String, _ value: String?) -> some View {
        if let value = value?.whenFilled { LabeledContent(label, value: value) }
    }
}

private struct TracklistEntry: View {
    let info: JSONValue

    var body: some View {
        let lists = info["media"]?.arrayValues?.compactMap { $0["tracks"]?.arrayValues } ?? []
        let tracks = lists.isEmpty ? info["tracklist"]?.arrayValues ?? [] : lists.flatMap { $0 }
        ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
            if let title = track["title"]?.stringValue ?? track.stringValue {
                LabeledContent(track["number"]?.stringValue?.whenFilled ?? String(index + 1), value: title)
            }
        }
    }
}

extension JSONValue {
    func replacingField(_ key: String, with value: JSONValue) -> JSONValue {
        .object((objectMembers ?? []).filter { $0.key != key } + [JSONMember(key, value)])
    }
}
