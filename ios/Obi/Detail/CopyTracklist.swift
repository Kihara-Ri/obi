// 按碟展开曲目及共用切换按钮，对照 web/src/components/Tracklist.tsx。
import ObiCore
import SwiftUI

struct CopyTracklist: View {
    let discs: [ReleaseDisc]
    let reference: Bool
    @State private var opened: Set<Int>

    init(discs: [ReleaseDisc], reference: Bool) {
        self.discs = discs
        self.reference = reference
        _opened = State(initialValue: CopyDetailPresentation.initialDiscs(count: discs.count))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            head
            if discs.count == 1, let disc = discs.first {
                VStack(alignment: .leading, spacing: 0) {
                    if !disc.title.isEmpty {
                        Text(disc.title).obiType(.caption).foregroundStyle(ObiInk.muted).padding(.horizontal, 14).padding(.top, 10)
                    }
                    tracks(disc)
                }
                .obiPanel(WebMetric.smallRadius)
            } else {
                VStack(spacing: 9) { ForEach(discs.indices, id: \.self) { row($0) } }
            }
        }
        .buttonStyle(.plain)
        .ledgerAnimation(value: opened)
        .ledgerAnimation(value: discs)
    }

    private var head: some View {
        let title = CopyDetailPresentation.tracksTitle(discs, reference: reference).split(separator: " ", maxSplits: 1)
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title.first ?? "").obiType(.body, .semibold).foregroundStyle(ObiInk.text)
            Text(title.count > 1 ? title[1] : "").obiType(.caption).foregroundStyle(ObiInk.muted)
            Spacer()
            if discs.count > 1 {
                let allOpen = discs.indices.allSatisfy { opened.contains($0) }
                Button(allOpen ? "全部收起" : "全部展开") { opened = allOpen ? [] : Set(discs.indices) }
                    .obiType(.caption).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
            }
        }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isHeader)
    }

    private func row(_ index: Int) -> some View {
        let disc = discs[index], open = opened.contains(index)
        return VStack(spacing: 0) {
            Button { opened.formSymmetricDifference([index]) } label: {
                HStack(spacing: 10) {
                    ObiIcon("opticaldisc", 18).foregroundStyle(ObiInk.muted).frame(width: 30, height: 30)
                        .background(ObiInk.panel, in: .rect(cornerRadius: 7)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(disc.label(reference: reference)).obiType(.filter, .semibold).foregroundStyle(ObiInk.text)
                        if !disc.title.isEmpty { Text(disc.title).obiType(.metadata).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(disc.tracks.count) 首").obiType(.metadata).monospacedDigit()
                    ObiFoldMark(open: open)
                }
                .foregroundStyle(ObiInk.muted).padding(.horizontal, 12).frame(minHeight: 52)
                .background(ObiInk.track).contentShape(Rectangle())
            }
            .accessibilityValue(open ? "已展开" : "已收起")
            if open { tracks(disc).entryTransition() }
        }
        .clipShape(.rect(cornerRadius: WebMetric.smallRadius)).obiPanel(WebMetric.smallRadius)
    }

    private func tracks(_ disc: ReleaseDisc) -> some View {
        VStack(spacing: 0) {
            ForEach(disc.tracks.indices, id: \.self) { index in
                let track = disc.tracks[index]
                if index > 0 { Rectangle().fill(ObiInk.line).frame(height: 1) }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(track.displayNumber).obiType(.metadata).foregroundStyle(ObiInk.faint)
                        .frame(minWidth: 22, alignment: .trailing).accessibilityHidden(true)
                    Text(track.title).obiType(.filter).foregroundStyle(ObiInk.text)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    if let duration = track.duration {
                        Text(duration).obiType(.metadata).foregroundStyle(ObiInk.muted).fixedSize()
                            .accessibilityLabel("时长 \(duration)")
                    }
                }
                .monospacedDigit().padding(.vertical, 7).frame(minHeight: 34)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 4)
    }
}
