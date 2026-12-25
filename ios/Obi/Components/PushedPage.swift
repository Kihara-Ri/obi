// 从首页推入的页面都要加 `.pushedPage()`。首页隐藏了系统导航条，右滑返回一开始系统就把它淡出，
// 中途松手取消后只改回「显示」标记，透明度仍停在 0，返回按钮和标题看不见，内容也顶上去。
// SwiftUI 的 `.toolbar(.visible)` 改的是同一个标记，修不了，所以在这里取消时重置一次。
import SwiftUI

extension View {
    func pushedPage() -> some View {
        background { NavigationBarKeeper().allowsHitTesting(false).accessibilityHidden(true) }
    }
}

private struct NavigationBarKeeper: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            transitionCoordinator?.animate(alongsideTransition: nil) { [weak self] context in
                if context.isCancelled { self?.restore() }
            }
        }

        private func restore() {
            guard let navigation = navigationController, !navigation.isNavigationBarHidden,
                  navigation.navigationBar.alpha < 1 else { return }
            // 只改透明度，顶部留白不会重算；藏一次再显示，两样一起恢复。同一帧内完成，不闪。
            navigation.setNavigationBarHidden(true, animated: false)
            navigation.setNavigationBarHidden(false, animated: false)
            navigation.navigationBar.alpha = 1
        }
    }
}
