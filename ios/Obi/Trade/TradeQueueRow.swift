// 离线写操作只显示队列状态及交易标识，对应 web/src/pages/{ShippingPage,SaleCard}.tsx 的售出中位置。
import SwiftUI

struct TradeQueueRow: View {
    let entry: TradeQueuePresentation.Entry
    var showSummary = true
    let openPending: () -> Void

    var body: some View {
        Group {
            if entry.needsAttention {
                Button(action: openPending) { label }
            } else {
                label
            }
        }
        .contentTransition(.opacity)
        .ledgerAnimation(value: entry)
    }

    private var label: some View {
        VStack(alignment: .leading) {
            if showSummary { Text(entry.operation.summary).obiType(.body, .semibold) }
            Label(entry.label, systemImage: entry.needsAttention ? "exclamationmark.circle" : "clock")
                .obiType(.control)
        }
    }
}
