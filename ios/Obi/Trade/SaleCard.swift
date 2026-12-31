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
    @State private var moreOpen = false

    private struct ActionSheet: Identifiable {
        let action: SaleAction
        var id: SaleAction { action }
    }

    var body: some View {
        let actions = TradePresentation.visibleActions(card, hasPendingWrite: queueEntry != nil)
        VStack(alignment: .leading, spacing: 10) {
            heading
            albums
            if let queueEntry {
                TradeQueueRow(entry: queueEntry, showSummary: false, openPending: context.openPending)
                    .entryTransition()
            } else {
                amounts(terms: actions.contains(.terms)).entryTransition()
                if !actions.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 7) { buttons(actions) }
                        VStack { buttons(actions) }
                    }.frame(maxWidth: .infinity, alignment: .trailing).entryTransition()
                }
            }
        }
        .obiType(.control).buttonStyle(.plain).padding(.horizontal, 15).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading).obiPanel(14)
        .shelfInset(14)
        .sheet(item: $sheet) { sheet in
            switch sheet.action {
            case .editCosts: SaleCostsSheet(ledger: context.ledger, card: card)
            case .terms: SaleTermsSheet(ledger: context.ledger, card: card)
            case .ship: SaleShipSheet(ledger: context.ledger, card: card)
            default: SaleConfirmationSheet(ledger: context.ledger, card: card, action: sheet.action)
            }
        }
        .sheet(isPresented: $moreOpen) {
            SaleMore(card: card, ledger: context.ledger, actions: actions)
        }
        .onChange(of: queueEntry) { _, next in if next != nil { moreOpen = false } }
        .ledgerAnimation(value: card)
        .ledgerAnimation(value: queueEntry)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if let badge = card.badge {
                    let returned = card.sale.status == "returned" || card.sale.status == "refunded"
                    Text(badge).obiBadge(card.isOverdue ? ObiInk.warning : returned ? ObiInk.blue : ObiInk.muted)
                        .fixedSize()
                        .accessibilityAddTraits(.isHeader).accessibilityHint(card.overdueHint ?? "")
                }
                TagLines(gap: 5) {
                    if let channel = card.sale.channel?.whenFilled { OrderChannel(name: channel) }
                    ForEach(card.info.indices, id: \.self) { index in
                        Text((index > 0 ? "· " : "") + card.info[index]).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let agent = card.agent {
                Label(TradePresentation.agentLabel(agent), systemImage: "arrow.trianglehead.clockwise")
                    .entryTransition()
            }
            if let note = card.countAndNote { Text(note).frame(minHeight: 19).entryTransition() }
        }
        .obiType(.caption).foregroundStyle(ObiInk.muted).contentTransition(.opacity)
    }

    /// 售出中的合单是一个待寄的包裹，和海外在途一样先收成一摞。
    @ViewBuilder private var albums: some View {
        let records = card.details.compactMap(\.record)
        if card.sale.status == "shipping" && records.count > 1 {
            ShipmentStack(records: records, page: .trade, covers: context.covers,
                          lastSynced: context.ledger.lastSynced) {
                VStack(alignment: .leading, spacing: 10) { detailRows(flies: false) }
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            detailRows(flies: true)
        }
    }

    private func detailRows(flies: Bool) -> some View {
        ForEach(card.details.indices, id: \.self) { index in
            detailRow(card.details[index], flies: flies)
        }
    }

    @ViewBuilder private func detailRow(_ detail: SaleDetail, flies: Bool) -> some View {
        if let record = detail.record {
            OrderAlbum(record: record, covers: context.covers, lastSynced: context.ledger.lastSynced,
                       iconOnly: card.waitDays != nil,
                       flightPage: flies ? (card.waitDays == nil ? .more : .trade) : nil) {
                if queueEntry == nil {
                    Text(TradePresentation.amount(detail.item.net?.decimal))
                        .obiType(.body, .bold).foregroundStyle(ObiInk.text)
                        .accessibilityLabel(card.netLabel + TradePresentation.amount(detail.item.net?.decimal))
                    if card.showsProfit {
                        Text(record.costLabel)
                        let profit = detail.item.profit
                        Text(profit.map { card.profitLabel + " " + $0.formatted(as: .cny) } ?? "利润待补")
                            .foregroundStyle(profit.map { $0.decimal < 0 ? ObiInk.red : ObiInk.green } ?? ObiInk.muted)
                    }
                }
            }
        } else {
            TradeAlbumName(record: nil)
        }
    }

    /// 与网页卡片同一句：售出中写还需收多少，收完尾款写已收。
    private func depositLine(_ deposit: String) -> String {
        if let remaining = card.remainingAfterDeposit {
            return "已收定金 \(deposit)，还需收 \(TradePresentation.amount(remaining))"
        }
        return "已收定金 \(deposit)" + (card.waitDays == nil || card.sale.balancePaid == nil ? "" : "，尾款已收")
    }

    private func amounts(terms: Bool) -> some View {
        VStack(alignment: .leading) {
            if !card.charges.isEmpty {
                Divider()
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    TagLines(gap: 5) {
                        ForEach(card.charges.indices, id: \.self) { index in
                            let charge = card.charges[index]
                            Text((index == 0 ? "" : "− ") + charge.label + " " +
                                 TradePresentation.originalAmount(yen: charge.yen, cny: charge.cny))
                        }
                    }.obiType(.caption).foregroundStyle(ObiInk.muted).frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
                    if terms { termsLink.entryTransition() }
                }
            }
            if let deposit = card.sale.deposit, deposit.decimal != 0 {
                Text(depositLine(deposit.formatted(as: .cny))).obiType(.caption, .semibold)
                    .foregroundStyle(ObiInk.highlight).contentTransition(.numericText()).entryTransition()
            }
            if card.details.count > 1 {
                TradeValue("\(card.netLabel)合计", TradePresentation.amount(card.net)).bold().entryTransition()
                if card.showsProfit {
                    let profit = TradePresentation.bundleProfit(card)
                    TradeValue(profit.title, profit.value).bold().entryTransition()
                    if card.hasUnknownProfits && card.knownShippingProfit != nil {
                        Text("部分成本待补").foregroundStyle(ObiInk.muted).entryTransition()
                    }
                }
            }
        }
    }

    /// 直接写在金额旁边：收进「⋯」时，想记定金或等着一起寄的人找不到。
    private var termsLink: some View {
        Button { sheet = ActionSheet(action: .terms) } label: {
            HStack(spacing: 3) {
                Text("定金与发货")
                Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
            }
            .obiType(.caption, .semibold).foregroundStyle(ObiInk.text).fixedSize()
            .padding(.vertical, 12).contentShape(Rectangle()).padding(.vertical, -12)
        }
        .accessibilityHint("已收定金、尾款日、发货状态和归属客户")
    }

    @ViewBuilder private func buttons(_ actions: [SaleAction]) -> some View {
        // 收货后只剩退款和修改费用，直接列出来。
        let more = card.sale.status == "complete" ? [] : actions.filter { [.refund, .cancel].contains($0) }
        if !more.isEmpty {
            Button { ObiHaptics.tick(); moreOpen = true } label: {
                Label("更多操作", systemImage: "ellipsis").labelStyle(.iconOnly)
                    .frame(width: 42, height: 42).obiPanel(10, fill: ObiInk.track)
            }
        }
        ForEach(actions.filter { !more.contains($0) && $0 != .terms }, id: \.self) { action in
            Button(TradePresentation.actionTitle(action, card: card)) {
                ObiHaptics.tick()
                sheet = ActionSheet(action: action)
            }
            .buttonStyle(ObiActionStyle(primary: [.payBalance, .ship, .receive].contains(action), quiet: [.undoRefund, .refund].contains(action)))
        }
    }
}
