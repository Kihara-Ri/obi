// 只为库存的实物封面建立过渡，交易、艺人等入口继续按原方式导航。
import SwiftUI

struct ShelfZoom: Hashable {
    let copy: CopyLink
    let order: [CopyLink]

    func hash(into hasher: inout Hasher) { hasher.combine(copy) }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.copy == rhs.copy && lhs.order == rhs.order }
}

extension EnvironmentValues {
    @Entry var shelfPath: Binding<NavigationPath>? = nil
    @Entry var shelfOrder: [CopyLink] = []
    @Entry var shelfNamespace: Namespace.ID? = nil
}

struct ShelfCoverSource: ViewModifier {
    let id: String?
    @Environment(\.shelfNamespace) private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        if let namespace, let id, !reduced {
            content.matchedTransitionSource(id: CopyLink(id), in: namespace)
        } else {
            content
        }
    }
}

// 与网页 ArtistButton 分开命中，避免在详情链接内再嵌一层导航控件。
private struct ArtistTarget: PreferenceKey {
    struct Target { let name: String; let bounds: Anchor<CGRect> }
    static var defaultValue: Target? { nil }
    static func reduce(value: inout Target?, nextValue: () -> Target?) {
        if let next = nextValue() { value = next }
    }
}

extension View {
    func shelfArtist(_ name: String) -> some View {
        anchorPreference(key: ArtistTarget.self, value: .bounds) { .init(name: name, bounds: $0) }
    }
}

struct ShelfLink<Content: View>: View {
    let copy: CopyLink
    let artist: String?
    @ViewBuilder let content: () -> Content
    @Environment(\.shelfOrder) private var order
    @Environment(\.shelfPath) private var path
    @Environment(\.isEnabled) private var enabled

    private func open(_ name: String? = nil) {
        guard enabled, let path else { return }
        if let name { path.wrappedValue.append(ArtistRoute(name: name)) }
        else { path.wrappedValue.append(ShelfZoom(copy: copy, order: order)) }
    }

    var body: some View {
        content()
            .overlayPreferenceValue(ArtistTarget.self) { target in
                GeometryReader { proxy in
                    // 一次点按只追加一条路由。重叠的两个 NavigationLink 会把详情压在艺人页下面。
                    let bounds = target.map { proxy[$0.bounds] }
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .local) { point in
                            open(bounds?.insetBy(dx: 0, dy: -2).contains(point) == true ? target?.name : nil)
                        }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open() }
            .accessibilityActions {
                if let artist, !artist.isEmpty { Button("查看艺人 " + artist) { open(artist) } }
            }
    }
}
