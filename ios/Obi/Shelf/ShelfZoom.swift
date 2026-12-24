// 从列表封面打开详情的路由和转场来源。库存、在途、售出中和交易记录共用。
import SwiftUI

struct ShelfZoom: Hashable {
    let copy: CopyLink
    let order: [CopyLink]
    /// 从哪里打开。返回时缩回同一处的封面。
    var place = Self.shelf
    static let shelf = "shelf"

    func hash(into hasher: inout Hasher) { hasher.combine(copy) }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.copy == rhs.copy && lhs.order == rhs.order && lhs.place == rhs.place }
}

extension EnvironmentValues {
    @Entry var shelfPath: Binding<NavigationPath>? = nil
    @Entry var shelfOrder: [CopyLink] = []
    @Entry var shelfNamespace: Namespace.ID? = nil
}

struct ShelfCoverSource: ViewModifier {
    let id: String?
    var place = ShelfZoom.shelf
    @Environment(\.shelfNamespace) private var namespace
    @Environment(\.coverFlight) private var flight
    @State private var last = LastFrame()
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        if let namespace, let id, !reduced {
            let key = CoverPlace(copy: CopyLink(id), place: place)
            content.matchedTransitionSource(id: key, in: namespace)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { last.value = $0 }
                .onAppear { flight?.add(key, last) }
                .onDisappear { flight?.remove(key, last) }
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
    let cover: String?
    var radius: CGFloat = 8
    @ViewBuilder let content: () -> Content
    @Environment(\.shelfOrder) private var order
    @Environment(\.shelfPath) private var path
    @Environment(\.isEnabled) private var enabled
    @Environment(\.coverFlight) private var flight

    private func open(_ name: String? = nil) {
        guard enabled, let path, RouteGate.open() else { return }
        if let name { path.wrappedValue.append(ArtistRoute(name: name)) }
        else {
            flight?.takeOff(CoverPlace(copy: copy, place: ShelfZoom.shelf), cover: cover, radius: radius)
            path.wrappedValue.append(ShelfZoom(copy: copy, order: order))
        }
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
