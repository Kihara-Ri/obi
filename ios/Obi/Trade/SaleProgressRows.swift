// 发货与定金的共用输入行，对照 web/src/forms/{SaleProgressRows,ShipMates}.tsx。
// 选「还没发货」才出现定金、尾款日和客户。委托交付的定金和客户以委托为准，这里不填。
import ObiCore
import ObiReserve
import ObiSync
import ObiTrade
import SwiftUI

struct SaleProgressRows: View {
    @Binding var draft: SaleProgressDraft
    let people: [SaleDelivery]
    var fixed = false
    /// 日元交易不记定金。
    var takesDeposit = true
    /// 修改已有交易时填寄出日期，新记录就是售出日期。
    var showsShipped = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        LabeledContent("发货") {
            ObiSegments(values: [false, true], selection: waiting) { Text($0 ? "还没发货" : "已发货") }
                .frame(maxWidth: 210)
                .accessibilityElement(children: .contain).accessibilityLabel("发货状态")
        }
        if showsShipped && !draft.awaitingShip {
            ObiDateChips(title: "发货日期", day: $draft.shippedDate).entryTransition()
        }
        if !fixed {
            if takesDeposit && (draft.awaitingShip || draft.hasDeposit) {
                TradeAmountField(title: "已收定金", currency: .cny, integer: false, placeholder: "没有就留空",
                                 value: draft.deposit, edit: setDeposit).entryTransition()
            }
            if draft.awaitingShip && draft.hasDeposit && draft.balancePaid.isEmpty {
                ObiDateChips(title: "尾款日", day: $draft.due, optional: true).entryTransition()
            }
            if draft.awaitingShip && !people.isEmpty { customers.entryTransition() }
        }
    }

    // 行是列表里的单独一行，增减要用显式动画。
    private func animate(_ change: () -> Void) { withAnimation(reduced ? nil : LedgerMotion.layout, change) }

    private var waiting: Binding<Bool> {
        Binding(get: { draft.awaitingShip }, set: { value in
            animate {
                draft.awaitingShip = value
                if !value && draft.shippedDate.isEmpty { draft.shippedDate = TradeRules.today() }
            }
        })
    }

    private func setDeposit(_ value: String) {
        var next = draft
        next.deposit = value
        if next.hasDeposit == draft.hasDeposit { draft = next } else { animate { draft = next } }
    }

    private var customers: some View {
        LabeledContent("一起发给") {
            ObiWrap {
                ForEach(people, id: \.personID) { person in
                    let on = draft.buyer == person.personID
                    Button(person.name) {
                        ObiHaptics.selection(from: draft.buyer, to: person.personID)
                        draft.buyer = on ? "" : person.personID
                    }
                    .buttonStyle(ObiChipStyle(on: on))
                }
            }
        }
    }
}

/// 合并发货的勾选列表：同一位客户其余还没寄出的交易。
struct SaleShipMates: View {
    let mates: [Sale]
    let snapshot: LedgerSnapshot
    @Binding var chosen: Set<String>

    var body: some View {
        Section {
            ForEach(mates, id: \.id) { sale in
                let on = sale.id.map(chosen.contains) == true
                Button { toggle(sale.id) } label: {
                    HStack(spacing: 12) {
                        ObiIcon(on ? "checkmark.square.fill" : "square", 22)
                            .foregroundStyle(on ? ObiInk.yellow : ObiInk.muted).contentTransition(.opacity)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title(sale)).foregroundStyle(ObiInk.text)
                            if sale.owed > 0 {
                                Text("还差尾款 \(TradePresentation.amount(sale.owed))")
                                    .obiType(.caption).foregroundStyle(ObiInk.warning)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .multilineTextAlignment(.leading).frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).ledgerAnimation(value: on)
            }
        } header: {
            Text("一起发出，运费按张数分到每一笔").obiType(.caption).foregroundStyle(ObiInk.muted).obiFormMargin(bottom: 8)
        }
    }

    private func title(_ sale: Sale) -> String {
        TradeLedger.details(of: sale, in: snapshot).map { TradePresentation.title($0.record) }.joined(separator: "、")
    }

    private func toggle(_ id: String?) {
        guard let id else { return }
        ObiHaptics.selection(from: chosen.contains(id), to: !chosen.contains(id))
        chosen.formSymmetricDifference([id])
    }
}

extension LedgerModel {
    /// 委托里的客户，可把交易归到某一位名下。
    var saleCustomers: [SaleDelivery] {
        ReserveLedger(snapshot).people.map { SaleDelivery(personID: $0.id, name: $0.name) }
    }
}
