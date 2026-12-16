// 手机网页 402 宽实测值。改 CSS 后重新测量再更新此处。
import Testing
import UIKit
@testable import Obi

@Test func matchesWebHeaderBoxModel() {
    #expect(WebMetric.actionHeight == 40)
    #expect(2 * (WebMetric.actionInset + 1 + WebMetric.actionSize) == 58)
    let segment = 2 * (WebMetric.switchLabelInset + WebMetric.actionSize)
    #expect(2 * (WebMetric.switchInset + 1 + segment) + WebMetric.switchGap == 138)
    #expect(WebMetric.dockHeight - 2 * (WebMetric.dockInset + 1) == WebMetric.dockItem)
    #expect(WebMetric.checkLead + WebMetric.rowGap == 34)
}

@Test @MainActor func bundlesShelfIconsAsTemplates() throws {
    for name in ["WebListViewIco", "WebCardViewIco"] {
        let icon = try #require(UIImage(named: name))
        #expect(icon.size == CGSize(width: 16, height: 16))
        #expect(icon.renderingMode == .alwaysTemplate)
    }
}
