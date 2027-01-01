// 保存提示的画面（参照系统耳机连接的灵动岛样式）：左封面，中间小字动作加大字专辑名，右边撤销倒计时圆环。
// 整行放在硬件岛下沿以下，免得文字被摄像头区域挡住。点左侧任意处收起；能撤销时只有圆环触发撤销。
import SwiftUI

struct ExpandedUndoContent: View {
    let text: String
    let until: Date?
    let layout: CGRect
    let safeTop: CGFloat
    let motion: ExpandedNoticeMotion
    let reduced: Bool
    let status: OperationNoticeStatus
    let art: [ArtworkReference]
    let loader: CoverLoader?
    let undo: (@MainActor () -> Void)?
    let dismiss: @MainActor () -> Void
    private var parts: (lead: String, detail: String) { NoticeText.split(text) }
    private var caption: String {
        status == .attention || parts.lead.isEmpty || parts.detail.isEmpty ? status.title : parts.lead
    }
    private var headline: String {
        status == .attention ? text : parts.detail.isEmpty ? (parts.lead.isEmpty ? text : parts.lead) : parts.detail
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: motion.visible ? ExpandedNoticeLayout.corner : 19, style: .continuous)
                    .fill(.black)
                    .frame(width: motion.visible ? layout.width : min(126, layout.width),
                           height: motion.visible ? layout.height : 37)
                    .opacity(motion.visible || !reduced ? 1 : 0)
                row
                    .padding(.horizontal, 22)
                    .frame(width: layout.width, height: 50)
                    .padding(.top, max(0, safeTop - 12 - layout.minY))
                    .opacity(motion.visible ? 1 : 0)
                    .allowsHitTesting(motion.visible)
            }
            .frame(width: layout.width, height: layout.height, alignment: .top)
            .offset(x: layout.minX, y: layout.minY)
            .accessibilityElement(children: .contain)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(reduced ? .easeOut(duration: 0.16) : .spring(response: 0.38, dampingFraction: 0.83)) {
                motion.visible = true
            }
        }
    }

    private var row: some View {
        HStack(spacing: 14) {
            Button(action: dismiss) {
                HStack(spacing: 14) {
                    NoticeCover(art: art, loader: loader, side: 48, fallback: status == .attention ? status.icon : "opticaldisc", tone: status == .attention ? status.color : .white.opacity(0.65))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(caption).font(.system(size: 13, weight: .medium))
                            .foregroundStyle(status == .attention ? Color.orange : Color.white.opacity(0.55))
                        Text(headline).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(status.title + "，" + text + "，关闭通知")
            trailing
        }
    }

    @ViewBuilder private var trailing: some View {
        if let undo {
            Button {
                guard !motion.busy else { return }
                motion.busy = true
                undo()
            } label: {
                ZStack {
                    NoticeCountdown(until: until)
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 18, weight: .bold))
                }
                .foregroundStyle(ObiInk.yellow)
                .frame(width: 50, height: 50)
                .contentShape(Circle())
            }
            .buttonStyle(.plain).disabled(motion.busy).accessibilityLabel("撤销")
        } else {
            Button(action: dismiss) {
                ZStack {
                    Circle().stroke(status.color, lineWidth: 4).padding(2)
                    Image(systemName: status == .attention ? "exclamationmark" : "checkmark")
                        .font(.system(size: 18, weight: .bold))
                }
                .foregroundStyle(status.color)
                .frame(width: 50, height: 50)
            }
            .buttonStyle(.plain).accessibilityLabel("关闭通知")
        }
    }
}

/// 撤销剩余时间：黄环按秒数匀速退到 0。撤销期固定 8 秒，见 LedgerModel.enqueue。
private struct NoticeCountdown: View {
    static let window: TimeInterval = 8
    let until: Date?
    @State private var left: CGFloat = 1

    var body: some View {
        ZStack {
            Circle().stroke(ObiInk.yellow.opacity(0.22), lineWidth: 4)
            Circle().trim(from: 0, to: left).stroke(style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(2)
        .onAppear {
            guard let until else { return }
            let seconds = max(0, until.timeIntervalSinceNow)
            left = min(1, seconds / Self.window)
            withAnimation(.linear(duration: seconds)) { left = 0 }
        }
        .accessibilityHidden(true)
    }
}
