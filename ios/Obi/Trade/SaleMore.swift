// 售出中「更多」保留订单上下文，取消确认时仍能改选另一项操作。
import ObiSync
import ObiTrade
import SwiftUI

struct SaleMore: View {
    let card: SaleCardModel
    let ledger: LedgerModel
    let actions: [SaleAction]
    @Environment(\.dismiss) private var dismiss
    @State private var selection: SaleAction?
    @State private var height: CGFloat = 260

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text(TradePresentation.saleTitle(card)).font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("关闭", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly).frame(width: 42, height: 42).obiFloating()
                }
                VStack(spacing: 0) {
                    if actions.contains(.refund) {
                        row(.refund, icon: "arrow.uturn.backward.circle", title: "退款 / 退货",
                            hint: "买家退款，或专辑退回到国内库存")
                    }
                    if actions.contains(.cancel) {
                        if actions.contains(.refund) { Divider() }
                        row(.cancel, icon: "arrow.counterclockwise", title: "撤销售出",
                            hint: "记错了或没成交，专辑回到原状态")
                    }
                }.obiPanel(14, fill: ObiInk.track)
            }
            .foregroundStyle(ObiInk.text).padding(18)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(ObiInk.panel)
        .ledgerAnimation(value: height)
        .sheet(isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } })) {
            if let selection {
                SaleConfirmationSheet(ledger: ledger, card: card, action: selection) { dismiss() }
            }
        }
    }

    private func row(_ action: SaleAction, icon: String, title: String, hint: String) -> some View {
        Button { selection = action } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title3).foregroundStyle(action == .cancel ? ObiInk.red : ObiInk.muted)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.bold()).foregroundStyle(action == .cancel ? ObiInk.red : ObiInk.text)
                    Text(hint).font(.caption).foregroundStyle(ObiInk.muted)
                }
            }.multilineTextAlignment(.leading).padding(.horizontal, 16).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
