// OrderBrands.plist 保留 web/src/components/shopIcons.ts 中别名顺序和原始 PNG。
import ObiTrade
import SwiftUI

struct OrderChannel: View {
    let name: String
    private struct Mark: Decodable {
        let keys: [String]
        let png: Data
    }
    private static let marks: [Mark] = {
        guard let url = Bundle.main.url(forResource: "OrderBrands", withExtension: "plist"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? PropertyListDecoder().decode([Mark].self, from: data)) ?? []
    }()

    /// 内置图标对应的品牌别名，购买渠道按它归组。
    static var brands: [[String]] { marks.map(\.keys) }

    static func icon(_ name: String) -> UIImage? {
        let lower = name.lowercased()
        guard let match = marks.first(where: { $0.keys.contains(where: { lower.contains($0) }) }) else { return nil }
        return UIImage(data: match.png)
    }

    var body: some View {
        Group {
            if let icon = Self.icon(name) {
                Image(uiImage: icon).resizable().scaledToFit()
            } else if name == TradeRules.privateChannel {
                Image(systemName: "person").obiType(.detail)
            } else {
                Text(String(name.prefix(1)).uppercased()).font(.system(size: 10, weight: .semibold))
            }
        }
        .frame(width: 16, height: 16).background(ObiInk.surface3)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .ignore).accessibilityLabel("平台 " + name)
        .contextMenu { Text("平台 " + name) }
    }
}
