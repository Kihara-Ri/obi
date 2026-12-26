// 逛店查重的灵动岛与锁屏样式。灵动岛底色固定为黑，锁屏跟随系统深浅色。
// 2026-12-26 用户：灵动岛没被好好用上。店里最想知道的是「刚扫的这张有没有」，所以紧凑态右侧直接写答案（有 2 / 买过 / 没有），
// 图标按答案着色（已有绿、买过橙、没买过白），不展开也能看懂；已查张数挪到展开后。
import ActivityKit
import SwiftUI
import WidgetKit

struct StoreLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StoreAttributes.self) { context in
            VStack(spacing: 12) {
                HStack {
                    StoreHeading()
                    Spacer()
                    StoreCount(count: context.state.count)
                }.foregroundStyle(.secondary)
                StoreAlbum(state: context.state)
                StoreButtons()
            }
            .padding(16)
            .widgetURL(QuickAction.scan.url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    StoreHeading().foregroundStyle(.yellow).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StoreCount(count: context.state.count).foregroundStyle(.yellow).padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 12) {
                        StoreAlbum(state: context.state).padding(.horizontal, 6)
                        StoreButtons()
                    }.padding(.top, 6)
                }
            } compactLeading: {
                Image(systemName: context.state.symbol).foregroundStyle(context.state.tint)
                    .contentTransition(.symbolEffect(.replace))
            } compactTrailing: {
                Text(context.state.short).font(.footnote.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(context.state.tint).contentTransition(.numericText())
                    .accessibilityLabel(context.state.answer)
            } minimal: {
                Image(systemName: context.state.symbol).foregroundStyle(context.state.tint)
                    .contentTransition(.symbolEffect(.replace)).accessibilityLabel(context.state.answer)
            }
            .widgetURL(QuickAction.scan.url)
            .keylineTint(.yellow)
        }
    }
}

private extension StoreAttributes.ContentState {
    var symbol: String {
        switch finding {
        case .owned: "checkmark.circle.fill"
        case .history: "clock.arrow.circlepath"
        case .missing: "barcode.viewfinder"
        }
    }

    /// 紧凑态放得下的答案。
    var short: String {
        switch finding {
        case .owned: "有 \(copies)"
        case .history: "买过"
        case .missing: "没有"
        }
    }

    /// 答案的颜色：形状（图标）和文字也各不相同，不只靠颜色。
    var tint: Color {
        switch finding {
        case .owned: .green
        case .history: .orange
        case .missing: .white
        }
    }

    var answer: String {
        switch finding {
        case .owned: "已有 \(copies) 张"
        case .history: "以前买过"
        case .missing: "没有买过"
        }
    }
}

private struct StoreHeading: View {
    var body: some View {
        Label("逛店查重", systemImage: "barcode.viewfinder").font(.footnote.weight(.semibold))
    }
}

private struct StoreCount: View {
    let count: Int
    var body: some View {
        Text("已查 \(count)").font(.footnote.weight(.semibold)).monospacedDigit()
            .contentTransition(.numericText())
    }
}

private struct StoreAlbum: View {
    let state: StoreAttributes.ContentState
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.title ?? "刚扫的专辑").font(.subheadline.weight(.semibold))
                if let artist = state.artist { Text(artist).font(.footnote).foregroundStyle(.secondary) }
            }.lineLimit(1)
            Spacer(minLength: 0)
            Label(state.answer, systemImage: state.symbol).font(.footnote.weight(.semibold)).fixedSize()
                .foregroundStyle(state.finding == .missing ? Color.primary : state.tint)
        }.contentTransition(.opacity)
    }
}

private struct StoreButtons: View {
    var body: some View {
        HStack(spacing: 10) {
            Button(intent: EndStoreCheck()) {
                Text("结束").frame(maxWidth: .infinity, minHeight: 36).background(.fill, in: .capsule)
            }
            Link(destination: QuickAction.scan.url) {
                Text("继续扫码").foregroundStyle(.black).frame(maxWidth: .infinity, minHeight: 36)
                    .background(.yellow, in: .capsule)
            }
        }
        .buttonStyle(.plain).font(.footnote.weight(.semibold))
    }
}
