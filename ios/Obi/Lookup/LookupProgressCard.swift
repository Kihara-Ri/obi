// 查询中的进度卡，对照 web/src/components/LookupProgress/LookupProgress.tsx。
// 服务器查完所有资料库才一次返回，没有逐个来源的进度，进度条只按时间填到九成，结果到了整张卡片被替换。
// 来源图标与网页 sourceIcons.ts 是同一套图。
import ObiEntry
import SwiftUI

struct LookupProgressCard: View {
    let sources: [ReleaseSource]
    let cancel: () -> Void
    @State private var filled = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ProgressView().controlSize(.small).tint(ObiInk.link).accessibilityHidden(true)
                Text("正在查询 \(sources.count) 个资料库").obiType(.row, .medium).foregroundStyle(ObiInk.text)
                    .contentTransition(.numericText()).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("正在查询" + sources.map(\.label).joined(separator: "、"))
                Button(action: cancel) {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark").obiType(.detail, .semibold).accessibilityHidden(true)
                        Text("取消").obiType(.control)
                    }
                    .foregroundStyle(ObiInk.text).padding(.horizontal, 14).frame(minHeight: 36)
                    .overlay { Capsule().strokeBorder(ObiInk.strongLine) }.contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityLabel("停止查询")
            }
            Capsule().fill(ObiInk.surface3).frame(height: 4)
                .overlay {
                    Capsule().fill(ObiInk.link).scaleEffect(x: filled ? 0.9 : 0.04, anchor: .leading)
                }
                .clipShape(Capsule()).accessibilityHidden(true)
            HStack(spacing: 8) {
                Text("查找：").obiType(.control).foregroundStyle(ObiInk.muted)
                Spacer(minLength: 0)
                ForEach(sources, id: \.self) { source in
                    Image("Source-\(source.rawValue)").resizable().scaledToFit()
                        .padding(source == .discogs || source == .itunes ? 0 : 4)
                        .frame(width: 28, height: 28).background(.white, in: Circle()).clipShape(Circle())
                        .overlay { Circle().strokeBorder(ObiInk.hairline) }
                        .entryTransition()
                }
            }
            .accessibilityHidden(true)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .obiPanel(14, fill: ObiInk.track)
        .ledgerAnimation(value: sources)
        .onAppear {
            withAnimation(reduced ? nil : .timingCurve(0.08, 0.75, 0.2, 1, duration: 14)) { filled = true }
        }
    }
}
