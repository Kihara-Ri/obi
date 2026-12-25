// 手机网页 402 宽实测值。改 CSS 后重新测量再更新此处。
import SwiftUI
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

/// 资源颜色缺一份时只会静默变成透明，编译不报错。这里核对深浅色和透明度都取得到。
@Test @MainActor func inkColorsFollowLightAndDark() {
    func hex(_ color: Color, _ style: UIUserInterfaceStyle) -> UInt32 {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b, a].reduce(0) { $0 << 8 | UInt32(($1 * 255).rounded()) }
    }
    #expect(hex(ObiInk.text, .light) == 0x1e2430ff)
    #expect(hex(ObiInk.text, .dark) == 0xe8ebf1ff)
    #expect(hex(ObiInk.nav, .light) == 0xf8f9fbeb)
    #expect(hex(ObiInk.glow, .dark) == 0xecd84a52)
    #expect(hex(ObiInk.scrim, .dark) == 0x06080cff)
    #expect(hex(ObiInk.fixed(0xffffff1f), .dark) == 0xffffff1f)
}
