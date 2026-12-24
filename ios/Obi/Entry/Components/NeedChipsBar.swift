// 只呈现调用方传入的缺项，按 key 执行胶囊补位与整行收起。
import SwiftUI

/// 可跳转到相应控件的缺项，key 必须在列表内唯一且稳定。
struct NeedChip: Identifiable, Hashable {
    /// 由调用方处理的字段标识。
    let key: String
    /// 面向用户的短标签。
    let label: String
    /// 保留同一字段的视图身份。
    var id: String { key }
}

/// 保存按钮上方的缺项条，放置位置和字段定位由调用方决定。
struct NeedChipsBar: View {
    /// 当前缺项，按表单顺序传入。
    let items: [NeedChip]
    /// 点胶囊时交回字段标识。
    let onPick: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lastCount = 0

    var body: some View {
        Group {
            if reduceMotion {
                staticHeightWithFade
            } else {
                NeedChipsHeight(progress: items.isEmpty ? 0 : 1) {
                    row(count: items.isEmpty ? lastCount : items.count)
                }
                .clipped()
                .opacity(items.isEmpty ? 0 : 1)
                .allowsHitTesting(!items.isEmpty)
                .accessibilityHidden(items.isEmpty)
                .ledgerAnimation(value: items)
            }
        }
        .onChange(of: items.count, initial: true) { _, count in
            if count != 0 { lastCount = count }
        }
    }

    private var staticHeightWithFade: some View {
        // 行高由当前内容立即决定，旧行仅在覆盖层淡出。
        VStack(spacing: 0) {
            if !items.isEmpty { row(count: items.count).hidden().accessibilityHidden(true) }
        }
        .frame(maxWidth: .infinity)
        .transaction { $0.animation = nil }
        .overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if !items.isEmpty {
                    row(count: items.count)
                        .fixedSize(horizontal: false, vertical: true)
                        .id(items)
                        .transition(.opacity)
                }
            }
            .animation(LedgerMotion.fade, value: items)
        }
    }

    private func row(count: Int) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                Text("还差")
                Text(count, format: .number)
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText())
                Text("项")
            }
            .obiType(.caption)
            .foregroundStyle(ObiInk.muted)
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("还差 \(count) 项")

            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(items) { item in
                        Button { onPick(item.key) } label: {
                            Text(item.label)
                                .obiType(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(DrawerPalette.accent.opacity(0.22), in: Capsule())
                                .frame(minHeight: 44)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .frame(minHeight: 44)
    }
}

/// 报告插值后的行高，但让内容一直以自然尺寸排版。
private struct NeedChipsHeight: Layout {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(.init(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: size.height * min(1, max(0, progress)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: .init(width: bounds.width, height: nil))
    }
}
