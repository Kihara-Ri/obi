// 逛店查重的灵动岛与锁屏样式。灵动岛底色固定为黑，锁屏跟随系统深浅色。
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
                Image(systemName: context.state.symbol).foregroundStyle(.yellow)
                    .contentTransition(.symbolEffect(.replace))
            } compactTrailing: {
                Text("已查 \(context.state.count)").font(.footnote.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(.yellow).contentTransition(.numericText())
            } minimal: {
                Text("\(context.state.count)").font(.footnote.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(.yellow).contentTransition(.numericText())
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
