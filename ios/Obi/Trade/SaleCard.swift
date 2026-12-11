// 销售单头部、逐张明细、费用与操作，对照 web/src/pages/SaleCard.tsx。
import ObiCore
import ObiSync
import ObiTrade
import SwiftUI

struct SaleCard: View {
    let card: SaleCardModel
    let queueEntry: TradeQueuePresentation.Entry?
    let context: TradeContext
    @State private var sheet: ActionSheet?

    private struct ActionSheet: Identifiable {
        let action: SaleAction
        var id: SaleAction { action }
    }

    var body: some View {
        let actions = TradePresentation.visibleActions(card, hasPendingWrite: queueEntry != nil)
        Section {
            heading
            ForEach(card.details.indices, id: \.self) { index in
                detailRow(card.details[index])
            }
            if let queueEntry {
                TradeQueueRow(entry: queueEntry, showSummary: false, openPending: context.openPending)
                    .entryTransition()
            } else {
                amounts.entryTransition()
                if !actions.isEmpty { buttons(actions).entryTransition() }
            }
        }
        .sheet(item: $sheet) { sheet in
            if sheet.action == .editCosts {
                SaleCostsSheet(ledger: context.ledger, card: card)
            } else {
                SaleConfirmationSheet(ledger: context.ledger, card: card, action: sheet.action)
            }
        }
        .ledgerAnimation(value: card)
        .ledgerAnimation(value: queueEntry)
    }

    private var heading: some View {
        VStack(alignment: .leading) {
            if let badge = card.badge {
                Label(badge, systemImage: card.isOverdue ? "clock.badge.exclamationmark" : "clock")
                    .font(.subheadline.weight(.semibold)).contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
            }
            if let hint = card.overdueHint {
                Text(hint).font(.footnote).foregroundStyle(.secondary).entryTransition()
            }
            if let channel = card.channelLabel { Text(channel).contentTransition(.opacity) }
            if let agent = card.agent {
                Label(TradePresentation.agentLabel(agent), systemImage: "arrow.trianglehead.clockwise")
                    .font(.subheadline).contentTransition(.opacity).entryTransition()
            }
            ForEach(card.info.indices, id: \.self) { index in
                Text(card.info[index]).foregroundStyle(.secondary).contentTransition(.opacity)
            }
            if let note = card.countAndNote {
                Text(note).foregroundStyle(.secondary).contentTransition(.opacity).entryTransition()
            }
        }
    }

    private func detailRow(_ detail: SaleDetail) -> some View {
        VStack(alignment: .leading) {
            if let id = detail.recordID, detail.record != nil {
                NavigationLink(value: CopyLink(id)) { album(detail.record) }
            } else {
                album(detail.record)
            }
            if queueEntry == nil {
                VStack(alignment: .leading) {
                    TradeValue(card.netLabel, TradePresentation.amount(detail.item.net?.decimal))
                    if card.showsProfit {
                        TradeValue(card.profitLabel, detail.item.profit?.formatted(as: .cny) ?? "待补")
                            .entryTransition()
                    }
                }
                .entryTransition()
            }
        }
    }

    private func album(_ record: Record?) -> some View {
        TradeAlbumName(record: record, showsCost: card.showsProfit && queueEntry == nil)
    }

    private var amounts: some View {
        VStack(alignment: .leading) {
            ForEach(card.charges, id: \.label) { charge in
                TradeValue(charge.label, TradePresentation.originalAmount(yen: charge.yen, cny: charge.cny))
            }
            if let deposit = card.sale.deposit, deposit.decimal != 0 {
                TradeValue("已收定金", deposit.formatted(as: .cny)).entryTransition()
                if let remaining = card.remainingAfterDeposit {
                    TradeValue("还需收", TradePresentation.amount(remaining)).entryTransition()
                }
            }
            if card.details.count > 1 {
                TradeValue("\(card.netLabel)合计", TradePresentation.amount(card.net)).entryTransition()
                if card.showsProfit {
                    let profit = TradePresentation.bundleProfit(card)
                    TradeValue(profit.title, profit.value).entryTransition()
                    if card.hasUnknownProfits && card.knownShippingProfit != nil {
                        Text("部分成本待补").foregroundStyle(.secondary).entryTransition()
                    }
                }
            }
        }
    }

    @ViewBuilder private func buttons(_ actions: [SaleAction]) -> some View {
        let more = actions.filter { $0 == .refund || $0 == .cancel }
        if !more.isEmpty {
            Menu {
                ForEach(more, id: \.self) { action in
                    Button(action.title, role: action == .cancel ? .destructive : nil) {
                        sheet = ActionSheet(action: action)
                    }
                }
            } label: {
                Label("更多操作", systemImage: "ellipsis.circle")
            }
        }
        ForEach(actions.filter { !more.contains($0) }, id: \.self) { action in
            Button(TradePresentation.actionTitle(action, card: card)) {
                sheet = ActionSheet(action: action)
            }
            .fontWeight(action == .receive ? .semibold : .regular)
        }
    }
}
