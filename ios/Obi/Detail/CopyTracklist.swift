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
        Section {
            ForEach(discs.indices, id: \.self) { index in
                let disc = discs[index]
                if discs.count == 1 {
                    if !disc.title.isEmpty { Text(disc.title).foregroundStyle(.secondary) }
                    tracks(disc)
                } else {
                    DisclosureGroup(isExpanded: Binding(get: { opened.contains(index) }, set: { expand in
                        if expand { opened.insert(index) } else { opened.remove(index) }
                    })) {
                        tracks(disc).entryTransition()
                    } label: {
                        LabeledContent {
                            Text("\(disc.tracks.count) 首")
                        } label: {
                            Text(disc.label(reference: reference))
                            if !disc.title.isEmpty { Text(disc.title) }
                        }
                    }
                }
            }
        } header: {
            VStack(alignment: .leading) {
                Text(CopyDetailPresentation.tracksTitle(discs, reference: reference)).obiSectionTitle()
                if discs.count > 1 {
                    let allOpen = discs.indices.allSatisfy { opened.contains($0) }
                    Button(allOpen ? "全部收起" : "全部展开") {
                        opened = allOpen ? [] : Set(discs.indices)
                    }
                    .buttonStyle(.borderless)
                    .contentTransition(.opacity)
                }
            }
        }
        .ledgerAnimation(value: opened)
        .ledgerAnimation(value: discs)
    }

    private func tracks(_ disc: ReleaseDisc) -> some View {
        ForEach(disc.tracks.indices, id: \.self) { index in
            let track = disc.tracks[index]
            HStack(alignment: .top) {
                VStack(alignment: .leading) {
                    Text(track.title).fixedSize(horizontal: false, vertical: true)
                    Text(track.displayNumber).obiType(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let duration = track.duration {
                    Text(duration)
                        .monospacedDigit()
                        .fixedSize()
                        .layoutPriority(1)
                        .accessibilityLabel("时长 \(duration)")
                }
            }
            .contentTransition(.opacity)
        }
    }
}
