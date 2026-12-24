// 编辑与交易类页面共用的面板容器：标题在上，取消和主按钮由内容放进底部 DrawerBar，下拉可收回。
// 对照 web/src/components/ui/Drawer.css 的手机抽屉与 forms/fields.css 的 .row-group。
import SwiftUI

/// 行内要展开日历这类高内容时让面板升到全高，收起后还原。
@MainActor @Observable
final class ObiPanelRoom {
    fileprivate(set) var detent: PresentationDetent
    private let short: PresentationDetent?
    private var raised = false

    init(height: CGFloat?) {
        short = height.map { .fraction($0) }
        detent = short ?? .large
    }

    func needs(_ more: Bool) {
        guard let short else { return }
        if more, detent != .large { raised = true; detent = .large }
        else if !more, raised { raised = false; detent = short }
    }
}

private struct ObiPanelFrame: ViewModifier {
    let height: CGFloat?
    @State private var room: ObiPanelRoom

    init(height: CGFloat?) {
        self.height = height
        _room = State(initialValue: ObiPanelRoom(height: height))
    }

    func body(content: Content) -> some View {
        NavigationStack { content }
            .environment(room)
            .tint(ObiInk.link)
            .presentationDetents(height.map { [.fraction($0), .large] } ?? [.large], selection: $room.detent)
            .presentationDragIndicator(.visible)
    }
}

extension View {
    /// 短表单露出下面的页面，需要时可拉到全高。长表单传空的 height 直接用全高。
    func obiEditSheet<Item: Identifiable, Content: View>(
        item: Binding<Item?>, height: @escaping (Item) -> CGFloat?, @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        sheet(item: item) { value in content(value).obiEditPanel(height: height(value)) }
    }

    /// 已由别处的 sheet 弹出时，内容自己套上同一个面板。
    func obiEditPanel(height: CGFloat? = nil) -> some View {
        modifier(ObiPanelFrame(height: height))
    }

    /// 面板里的行组卡片：小号灰标签在左，输入值在右。
    func obiFormCard() -> some View {
        listStyle(.insetGrouped).scrollContentBackground(.hidden).background(ObiInk.panel)
            .contentMargins(.top, 8, for: .scrollContent)
            .labeledContentStyle(ObiFormRowStyle())
    }
}

extension View {
    @ViewBuilder func obiFormRows(_ enabled: Bool = true) -> some View {
        if enabled { listRowBackground(ObiInk.page).listRowSeparatorTint(ObiInk.line)
            .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] } } else { self }
    }
}

extension View {
    /// 不进卡片的内容放在行组的页眉或页脚，如专辑行和到手预览。放成单独一行会被分组圆角裁掉边角。
    func obiFormMargin(top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
        textCase(nil).listRowInsets(EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0))
    }
}

struct ObiFormRowStyle: LabeledContentStyle {
    @Environment(\.dynamicTypeSize) private var size

    func makeBody(configuration: Configuration) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            configuration.label.obiType(.control, .medium).foregroundStyle(ObiInk.muted).fixedSize()
            configuration.content.obiType(.body).foregroundStyle(ObiInk.text)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// 行组上方的标题，一般是正在编辑的专辑名。
struct ObiFormTitle: View {
    let text: String

    var body: some View {
        Text(text).obiType(.row, .semibold).foregroundStyle(ObiInk.text).textCase(nil)
            .padding(.bottom, 4).listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 4, trailing: 0))
    }
}
