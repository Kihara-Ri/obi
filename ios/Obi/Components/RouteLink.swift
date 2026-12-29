// 点一次只打开一页的导航入口。系统列表里点一行会同时触发这一行的全部 NavigationLink，
// 封面、标题、艺人各开一页，所以带多个入口的行改用按钮追加路由。
import SwiftUI

struct RouteLink<Route: Hashable, Label: View>: View {
    let value: Route
    /// 追加路由之前做的事，例如让封面起飞。
    var before: () -> Void = {}
    @ViewBuilder let label: () -> Label
    @Environment(\.shelfPath) private var path

    var body: some View {
        if let path {
            Button {
                guard RouteGate.open() else { return }
                before()
                path.wrappedValue.append(value)
            } label: { label() }
            .accessibilityAddTraits(.isLink).accessibilityRemoveTraits(.isButton)
        } else {
            NavigationLink(value: value, label: label)
        }
    }
}

/// 能继续点进专辑或艺人的二级页。必须走路由：用 `NavigationLink { 页面 }` 打开的页面不在路径里，
/// 之后追加的页面会排到它下面。
enum LedgerRoute: Hashable {
    case history(CopyLink), shipment(String, focus: CopyLink? = nil), sale(String), trash, lookup(String)
}

/// 打开专辑详情。旁边标了同一 place 的封面会飞进详情，返回时缩回那里。弹窗里没有转场，按普通页面推入。
struct CopyRouteLink<Label: View>: View {
    let copy: CopyLink
    let cover: String?
    let place: String
    @ViewBuilder let label: () -> Label
    @Environment(\.shelfNamespace) private var namespace
    @Environment(\.coverFlight) private var flight

    var body: some View {
        if namespace == nil {
            RouteLink(value: copy, label: label)
        } else {
            RouteLink(value: ShelfZoom(copy: copy, order: [], place: place), before: {
                flight?.takeOff(CoverPlace(copy: copy, place: place), cover: cover)
            }, label: label)
        }
    }
}

/// 推入动画期间连点只算一次。
@MainActor enum RouteGate {
    private static var last: ContinuousClock.Instant?

    static func open(at now: ContinuousClock.Instant = .now) -> Bool {
        if let last, now - last < .milliseconds(450) { return false }
        last = now
        return true
    }
}

/// 弹窗自己的导航栈。弹窗会继承主页面的路由，不隔开的话，在弹窗里点击会推到背后的页面上。
struct RouteStack<Content: View>: View {
    @State private var path = NavigationPath()
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack(path: $path, root: content)
            .environment(\.shelfPath, $path)
            .environment(\.shelfNamespace, nil)
            .environment(\.coverFlight, nil)
    }
}
