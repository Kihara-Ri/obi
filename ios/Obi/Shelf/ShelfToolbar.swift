// 对照 ShelfPage、Dropdown 和 shelf.css。菜单锚定工具栏，不改变下方结果位置。
import ObiShelf
import SwiftUI

enum ShelfMenu { case sort, medium }

private struct ShelfAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

struct ShelfToolbar: View {
    let acquisition, listed, hasVinyl: Bool
    @Binding var menu: ShelfMenu?
    @Binding var sort: ShelfSort
    @Binding var medium: ShelfMedium
    @Binding var display: ShelfDisplay

    var body: some View {
        HStack(spacing: 8) {
            if hasVinyl { trigger(.medium, medium.label).entryTransition() }
            trigger(.sort, sort.effective(acquisition: acquisition, listed: listed).label)
            ObiSegments(values: [.list, .cards], selection: $display) { mode in
                HStack(spacing: 6) {
                    Image(mode == .list ? "WebListViewIco" : "WebCardViewIco").accessibilityHidden(true)
                    if !hasVinyl { Text(mode == .list ? "列表" : "卡片") }
                }.accessibilityElement(children: .ignore).accessibilityLabel(mode.label)
            }.frame(width: hasVinyl ? 96 : nil)
        }.ledgerAnimation(value: hasVinyl)
    }

    private func trigger(_ kind: ShelfMenu, _ title: String) -> some View {
        let active = menu == kind
        return Button {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            menu = active ? nil : kind
        } label: {
            HStack(spacing: 8) {
                Text(title).contentTransition(.opacity)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").obiType(.tag).foregroundStyle(ObiInk.muted)
                    .rotationEffect(.degrees(active ? 180 : 0))
            }.obiType(.control, .medium).foregroundStyle(ObiInk.text)
                .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 46)
                .obiPanel(10, fill: active ? ObiInk.surface3 : ObiInk.panel)
        }
        .buttonStyle(.plain).accessibilityLabel(kind == .sort ? "排序方式" : "介质").accessibilityValue(title)
        .anchorPreference(key: ShelfAnchor.self, value: .bounds) { active ? $0 : nil }
        .ledgerAnimation(value: active).ledgerAnimation(value: title)
    }
}

struct ShelfOptionsLayer: ViewModifier {
    let acquisition, listed: Bool
    @Binding var menu: ShelfMenu?
    @Binding var sort: ShelfSort
    @Binding var medium: ShelfMedium
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(ShelfAnchor.self) { anchor in
            GeometryReader { proxy in
                if let anchor, let menu {
                    let rect = proxy[anchor]
                    let choices = ShelfSort.options(acquisition: acquisition, listed: listed)
                    let height = min(236, CGFloat(menu == .medium ? 3 : choices.count) * 44 + 12)
                    let up = rect.maxY + height + 5 > proxy.size.height && rect.minY > height
                    let width = max(rect.width, 144)
                    Color.clear.contentShape(Rectangle()).onTapGesture { self.menu = nil }
                    ScrollView {
                        VStack(spacing: 0) {
                            if menu == .medium {
                                ForEach(ShelfMedium.allCases, id: \.self) { item in
                                    option(item.label, medium == item) { medium = item }
                                }
                            } else {
                                ForEach(choices, id: \.self) { item in
                                    option(item.label, sort.effective(acquisition: acquisition, listed: listed) == item) { sort = item }
                                }
                            }
                        }.padding(6)
                    }.scrollBounceBehavior(.basedOnSize)
                        .frame(width: width, height: height)
                        .background(ObiInk.surface3, in: RoundedRectangle(cornerRadius: 11))
                        .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(ObiInk.strongLine) }
                        .shadow(color: .black.opacity(0.17), radius: 14, y: 9)
                        .offset(x: max(16, rect.maxX - width), y: up ? rect.minY - height - 5 : rect.maxY + 5)
                        .accessibilityAction(.escape) { self.menu = nil }
                        .transition(reduced ? .opacity : .opacity.combined(with: .offset(y: up ? 6 : -6)))
                }
            }
            .animation(reduced ? nil : LedgerMotion.stack, value: menu)
        }
    }

    private func option(_ title: String, _ active: Bool, pick: @escaping () -> Void) -> some View {
        Button { pick(); menu = nil } label: {
            Text(title).obiType(.control).foregroundStyle(active ? ObiInk.black : ObiInk.text)
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(active ? ObiInk.yellow : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
}
