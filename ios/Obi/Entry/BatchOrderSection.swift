// 批量采购的整单信息。渠道和金额用单张录入的同一批控件，对照 web/src/forms/BatchPurchaseForm.tsx。
import ObiCore
import ObiEntry
import SwiftUI

struct BatchOrderSection: View {
    @Binding var common: BatchPurchase
    /// 已有核对过的唱片时不能再换币种。
    let locked: Bool
    let circulation: Bool
    let locations: [String]

    @FocusState private var focus: EntryAnchor?
    @AccessibilityFocusState private var announced: EntryAnchor?

    var body: some View {
        Section("整单购买信息") {
            LabeledContent("币种") {
                ObiSegments(values: [Currency.jpy, .cny], selection: $common.currency, height: 30) {
                    Text($0 == .jpy ? "日元" : "人民币")
                }.frame(maxWidth: 190).disabled(locked)
            }
            LabeledContent("买入日期") {
                DatePicker("买入日期", selection: Binding(
                    get: { EntryPurchaseDay.parse(common.date) ?? .now },
                    set: { common.date = EntryPurchaseDay.style.format($0) }
                ), displayedComponents: .date).labelsHidden().obiCompactPicker()
            }
            EntryShopField(value: common.location, onChange: { common.location = $0 }, locations: locations,
                           focus: $focus, announced: $announced)
            LabeledContent("订单号（选填）") { TextField("订单号", text: $common.order).multilineTextAlignment(.trailing) }
            if circulation {
                LabeledContent("入库位置") {
                    ObiSegments(values: ["overseas", "domestic"], selection: $common.status, height: 30) {
                        Text($0 == "overseas" ? "海外库存" : "国内库存")
                    }.frame(maxWidth: 190)
                }
            }
            amount("整单优惠", \.coupon, .coupon, integer: common.currency == .jpy)
            amount("整单运费", \.postage, .buyPostage, integer: common.currency == .jpy)
            amount("整单额外费用", \.fees, .fees, integer: false)
            Text("按实体唱片张数等额分摊，尾差按加入顺序分配。").obiType(.caption).foregroundStyle(ObiInk.muted)
        }
        .environment(\.exchangeDay, common.date)
    }

    /// 0 显示成占位符，点进去直接输数；清空就是 0。
    private func amount(_ title: String, _ key: WritableKeyPath<BatchPurchase, String> & Sendable,
                        _ anchor: EntryAnchor, integer: Bool) -> some View {
        let value = common[keyPath: key]
        return EntryAmountRow(title: title, anchor: anchor, placeholder: "0", integer: integer,
                              modelValue: value == "0" ? "" : value,
                              onEdit: { common[keyPath: key] = $0.isEmpty ? "0" : EntryAmount.forParsing($0) },
                              focus: $focus, announced: $announced, direct: nil)
            // 换币种时整单金额归零，输入框跟着重建。
            .id(title + common.currency.rawValue)
    }
}
