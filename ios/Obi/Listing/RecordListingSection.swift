// 副本详情的上架状态、商品页与编辑入口，对照 web/src/forms/{DetailDrawer.tsx,detail/ManagePage.tsx}。
import ObiCore
import ObiFlow
import ObiSync
import SwiftUI

struct RecordListingSection: View {
    let record: Record

    @Environment(\.tradeContext) private var context
    @Environment(\.openURL) private var openURL
    @State private var actions = ListingActions()

    var body: some View {
        let ledger = context?.ledger
        let trading = ledger.map { LedgerModules($0.snapshot).trading } ?? false
        Group {
            if let ledger, trading {
                listingSection(ledger).entryTransition()
            }
        }
        .onChange(of: trading) { _, enabled in
            if !enabled { actions.form = nil }
        }
        .ledgerAnimation(value: trading)
    }

    private func listingSection(_ ledger: LedgerModel) -> some View {
        @Bindable var actions = actions
        let details = ListingDetails(record)
        let queue = record.id.map { ListingPresentation.operations(ledger.pending, id: $0) } ?? []
        let available = ListingAvailability(records: [record], snapshot: ledger.snapshot)
        let action = record.id.flatMap { available[$0] }
        return Section("上架") {
            LabeledContent("状态", value: details.listed ? "已上架" : "未上架")
                .contentTransition(.opacity)
            if details.listed {
                LabeledContent("平台", value: details.channel.whenFilled ?? "未记录")
                    .contentTransition(.opacity)
                    .entryTransition()
                productRow(details.product)
            }
            if details.canEdit {
                Button("编辑上架信息", systemImage: "pencil") { actions.form = .edit(record) }
                    .disabled(ListingPresentation.blocksAction(queue, busy: actions.submission.busy))
                    .entryTransition()
            }
            if let action {
                ListingActionButton(action: action, record: record, ledger: ledger, actions: actions)
                    .entryTransition()
            }
            FlowQueueStatus(ledger: ledger, operations: queue)
        }
        .sheet(item: $actions.form) { $0.content(ledger: ledger) }
        .flowFeedback(actions.submission)
        .ledgerAnimation(value: details)
        .ledgerAnimation(value: action)
        .ledgerAnimation(value: queue)
    }

    @ViewBuilder private func productRow(_ product: ListingProductLink?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("链接").layoutPriority(1)
            Group {
                if let product {
                    Button { open(product) } label: {
                        HStack(spacing: 4) {
                            Text("打开商品页面")
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                                .fixedSize()
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.borderless)
                    .entryTransition()
                } else {
                    Text("未记录").foregroundStyle(.secondary).entryTransition()
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
        .entryTransition()
    }

    private func open(_ product: ListingProductLink) {
        guard let app = product.app else { openURL(product.web); return }
        openURL(app) { accepted in
            if !accepted { openURL(product.web) }
        }
    }
}
