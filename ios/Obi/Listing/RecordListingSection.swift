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
        return ObiSection("上架") {
            ObiRows {
                LabeledContent("状态", value: details.listed ? "已上架" : "未上架").contentTransition(.opacity)
                if details.listed {
                    LabeledContent("平台") {
                        HStack(spacing: 6) {
                            if let name = details.channel.whenFilled { OrderChannel(name: name).accessibilityHidden(true) }
                            Text(details.channel.whenFilled ?? "未记录").contentTransition(.opacity)
                        }
                    }
                    LabeledContent("链接") { productLink(details.product) }
                }
            }
            if !queue.isEmpty { FlowQueueStatus(ledger: ledger, operations: queue).padding(.vertical, 9) }
            if details.canEdit {
                ObiEntryButton("编辑上架信息") { actions.form = .edit(record) }
                    .disabled(ListingPresentation.blocksAction(queue, busy: actions.submission.busy))
                    .entryTransition()
            }
        }
        .sheet(item: $actions.form) { $0.content(ledger: ledger) }
        .flowFeedback(actions.submission)
        .ledgerAnimation(value: details)
        .ledgerAnimation(value: queue)
    }

    @ViewBuilder private func productLink(_ product: ListingProductLink?) -> some View {
        if let product {
            Button { open(product) } label: {
                HStack(spacing: 4) {
                    Text("打开商品页面").underline()
                    Image(systemName: "arrow.up.right").obiType(.caption).accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain).entryTransition()
        } else { Text("未记录").entryTransition() }
    }

    private func open(_ product: ListingProductLink) {
        guard let app = product.app else { openURL(product.web); return }
        openURL(app) { accepted in
            if !accepted { openURL(product.web) }
        }
    }
}
