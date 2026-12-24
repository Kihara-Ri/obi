// 艺人候选列表与没找到、连不上的说明，对照 web/src/components/ArtistResolution.tsx。
import ObiArtist
import SwiftUI

struct ArtistCandidates: View {
    let result: ArtistResolveResponse
    let candidates: [ArtistCandidate]
    @Binding var selectedID: String?
    let retry: () -> Void

    var body: some View {
        switch result.status {
        case "not_found": message("资料库暂未找到该艺人。", "本地收藏不受影响。可调整名称重新搜索。")
        case "unavailable":
            message("暂时无法连接资料库。", "本地收藏仍可使用。") {
                if result.error == nil { Button("重试", action: retry).buttonStyle(ObiActionStyle(primary: false)) }
            }
        default: list
        }
    }

    private var list: some View {
        Section {} header: {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("找到 \(candidates.count) 位候选").obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                    ForEach(notes, id: \.self) { Text($0) }
                }
                ForEach(candidates) { candidate in
                    VStack(alignment: .leading, spacing: 4) {
                        ObiPickCard(on: selectedID == candidate.id) { selectedID = candidate.id } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(candidate.name).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                                Text(ArtistPresentation.candidateFacts(candidate))
                                Text(ArtistPresentation.evidence(candidate)).obiType(.metadata)
                            }
                        }
                        if let url = candidate.sourceURL {
                            Link("核对来源 ↗", destination: url).foregroundStyle(ObiInk.link).frame(minHeight: 32)
                                .accessibilityLabel("核对 \(candidate.name) 的 MusicBrainz 资料")
                        }
                    }
                    .entryTransition()
                }
            }
            .obiType(.caption).foregroundStyle(ObiInk.muted).obiFormMargin()
        }
    }

    private var notes: [String] {
        var notes = ArtistPresentation.homonyms(candidates)
        notes.append(candidates.count == 1 ? "唯一候选将自动采用。" : "本地专辑暂时无法确定唯一艺人，请选择对应的资料。")
        if let count = result.searchCount, count > candidates.count {
            notes.append("来源共返回 \(count) 个结果，当前显示前 \(candidates.count) 位。")
        }
        if !result.evidenceComplete { notes.append("专辑核对或来源结果尚不完整。") }
        return notes
    }

    private func message(_ title: String, _ note: String, @ViewBuilder action: () -> some View = { EmptyView() }) -> some View {
        Section {} header: {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                Text(note).obiType(.caption).foregroundStyle(ObiInk.muted)
                action()
            }
            .obiFormMargin()
        }
    }
}
