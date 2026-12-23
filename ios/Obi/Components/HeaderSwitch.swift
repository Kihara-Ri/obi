// 库存／展示、想要／委托共用的两段浮动顶栏。
import SwiftUI

struct HeaderSwitch<Value: Hashable>: View {
    @Binding var value: Value
    let choices: [Value]
    let title: (Value) -> String
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var width: CGFloat { 2 * (WebMetric.actionSize + WebMetric.switchLabelInset) }
    var body: some View {
        HStack(spacing: WebMetric.switchGap) {
            ForEach(choices, id: \.self) { choice in
                Button {
                    ObiHaptics.selection(from: value, to: choice)
                    value = choice
                } label: {
                    Text(title(choice)).foregroundStyle(choice == value ? ObiInk.text : ObiInk.muted)
                        .webSize(WebMetric.actionSize, choice == value ? .semibold : .medium).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(width: width, height: WebMetric.actionHeight - 2 * (WebMetric.switchInset + 1)).contentShape(Capsule())
                }.accessibilityAddTraits(choice == value ? .isSelected : [])
            }
        }.background(alignment: .leading) {
            Capsule().fill(ObiInk.thumb).overlay { Capsule().strokeBorder(ObiInk.hairline) }
                .shadow(color: ObiInk.shadowInk, radius: 3, y: 2)
                .frame(width: width).offset(x: value == choices.first ? 0 : width + WebMetric.switchGap)
                .animation(reduced ? nil : LedgerMotion.slide, value: value)
        }.padding(WebMetric.switchInset + 1).headerGlass()
    }
}

struct ReserveEmpty: View {
    let orders, waiting: Bool
    let add: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "rectangle.split.2x1").obiType(.amount).foregroundStyle(ObiInk.faint)
            Text(orders ? "还没有委托。客户托你找的专辑按委托记在这里，买到时会提醒你。" :
                    "还没有想要的专辑。搜专辑名或艺人加进来，买到时扫码定版本，会自动记为已入手。")
                .obiType(.control).foregroundStyle(ObiInk.muted).multilineTextAlignment(.center)
            Button(orders ? "新委托" : "添加专辑", action: add)
                .buttonStyle(ObiActionStyle(primary: true)).disabled(waiting)
        }.frame(maxWidth: .infinity).padding(.top, 30)
    }
}
