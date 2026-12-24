// 存相册按钮与结果提示，对照 web/src/components/PhotoDownload/PhotoDownload.tsx 和 ui/LightboxBar.tsx。
// 状态靠形状区分：下载箭头（可点）→ 转圈（处理中）→ 对勾（刚完成）。三种图标占同一个画框，按钮大小不变。
import SwiftUI

struct PhotoSaveButton: View {
    let label: String
    let phase: PhotoSaver.Phase
    /// 详情页的描边方框。顶栏里由系统画底。
    var outlined = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                switch phase {
                case .idle: ObiIcon(.web(.download), outlined ? 20 : 26).entryTransition()
                case .working: ProgressView().controlSize(.small).entryTransition()
                case .done: ObiIcon("checkmark", 20).foregroundStyle(ObiInk.green).entryTransition()
                }
            }
            .foregroundStyle(outlined ? AnyShapeStyle(ObiInk.muted) : AnyShapeStyle(.tint))
            .frame(width: outlined ? 36 : 26, height: outlined ? 36 : 26)
            .overlay {
                if outlined {
                    RoundedRectangle(cornerRadius: WebMetric.smallRadius)
                        .strokeBorder(phase.notice == nil ? ObiInk.line : ObiInk.green)
                }
            }
            .frame(minWidth: outlined ? 44 : nil, minHeight: outlined ? 44 : nil, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .disabled(phase == .working)
        .ledgerAnimation(value: phase)
        .accessibilityLabel(label)
        .accessibilityValue(phase == .working ? "处理中" : phase.notice ?? "")
    }
}

private struct PhotoSaving: ViewModifier {
    @Bindable var saver: PhotoSaver
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            // 浮在照片上，不推动旁边的内容。
            .overlay(alignment: .bottom) {
                ZStack {
                    if let notice = saver.phase.notice {
                        Label(notice, icon: "checkmark", size: 16)
                            .obiType(.control, .medium).foregroundStyle(ObiInk.text)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(ObiInk.panel, in: Capsule())
                            .overlay { Capsule().strokeBorder(ObiInk.strongLine) }
                            .entryTransition()
                    }
                }
                .padding(.bottom, 12)
                .allowsHitTesting(false)
                .ledgerAnimation(value: saver.phase)
            }
            .sheet(item: $saver.sharing) { sharing in
                FileShareSheet(urls: sharing.files) { _, failed in
                    saver.sharing = nil
                    if failed { saver.error = "分享失败，请重试" }
                }
                .presentationDetents([.medium, .large])
            }
            .alert("没有相册权限", isPresented: $saver.denied) {
                Button("去设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("在设置里允许 Obi 添加照片，才能保存到相册。")
            }
            .alert("操作失败", isPresented: Binding(get: { saver.error != nil }, set: { if !$0 { saver.error = nil } })) {
                Button("好", role: .cancel) {}
            } message: {
                Text(saver.error ?? "")
            }
            .sensoryFeedback(trigger: saver.phase) { _, next in next.notice == nil ? nil : .success }
            .sensoryFeedback(.error, trigger: saver.error) { _, next in next != nil }
            .onChange(of: saver.phase) { _, next in
                if let notice = next.notice { AccessibilityNotification.Announcement(notice).post() }
            }
    }
}

extension View {
    func photoSaving(_ saver: PhotoSaver) -> some View { modifier(PhotoSaving(saver: saver)) }
}
