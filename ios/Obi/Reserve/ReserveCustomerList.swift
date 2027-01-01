// 委托客户、进度和历史，对照 web/src/pages/{ReservationCard,ReservationsPage}.tsx。
import ObiCore
import ObiReserve
import ObiSync
import ObiTrade
import SwiftUI

struct ReserveCustomerList: View {
    @Binding var exportPerson: ReservePerson?
    let doc: ReserveLedger
    let records: [Record]
    let model: LedgerModel
    let covers: CoverLoader?
    let waiting: Bool
    let open: (ReserveRoute) -> Void
    let toggle: (ReserveTarget) -> Void
    let delete: (ReserveTarget) -> Void
    let showPending: () -> Void
    /// 两位以上客户时顶部按客户切换：nil = 全部，只放总览和摘要。
    let picked: String?
    let pick: (String?) -> Void

    private var showsProfit: Bool { LedgerModules(modules: model.tables.modules).acquisition }
    private var shown: [ReservePerson] {
        doc.people.count > 1 ? doc.customers.filter { $0.id == picked } : doc.customers
    }

    var body: some View {
        if doc.people.isEmpty {
            Section {
                ReserveEmpty(orders: true, waiting: waiting) { open(.newOrder(nil)) }
                    .listRowBackground(Color.clear).entryTransition()
            }
        } else {
            if shown.isEmpty { overview }
            ForEach(shown) { person in
                Section {
                    Button { open(.person(person)) } label: {
                        ReserveCustomerHeader(person: person).padding(.top, 5)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("编辑客户").obiCardRow(.top).listRowSeparator(.hidden)
                    if person.items.contains(where: { !$0.isLocked }) {
                        ReserveMoneyStrip(totals: totals([person]), showsProfit: showsProfit)
                            .listRowSeparator(.hidden).entryTransition()
                    }
                    actions(person)
                    ForEach(person.openOrders) { order in orderRows(person, order) }
                    if !person.completedOrders.isEmpty {
                        ReserveHistory(title: "已完成 \(person.completedOrders.count) 次委托") {
                            ForEach(person.completedOrders) { order in orderRows(person, order) }
                        }
                        .entryTransition()
                    }
                    ObiCardEdge(.bottom)
                }
            }
        }
    }

    private func totals(_ people: [ReservePerson]) -> ReserveTotals {
        ReserveTotals(people) { id in records.first { $0.id == id } }
    }

    @ViewBuilder private var overview: some View {
        Section {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(doc.activeCount) 位进行中　待找 \(doc.wantedCount)　已找到 \(doc.foundCount)")
                    .obiType(.caption).monospacedDigit().foregroundStyle(ObiInk.muted).padding(.bottom, 8)
                ReserveMoneyStrip(totals: totals(doc.customers), showsProfit: showsProfit, overall: true)
            }
            .padding(.vertical, 4).obiCardRow(.whole).entryTransition()
        }
        ForEach(doc.customers) { person in
            Section {
                ReserveSummaryRow(person: person, records: records, covers: covers, lastSynced: model.lastSynced,
                                  showsProfit: showsProfit) { pick(person.id) }
                    .obiCardRow(.whole).entryTransition()
            }
        }
    }

    /// 放在客户名字下面：专辑一多，压在最后就要滑到底才找得到。
    @ViewBuilder private func actions(_ person: ReservePerson) -> some View {
        let delivery = ReserveDelivery(person, records: records)
        let queue = TradeQueuePresentation(model.pending)
        let entry = delivery?.recordIDs.compactMap { queue.entry(forCopy: $0) }.first
        FitRow(gap: 8, lineGap: 8) {
            if let delivery, entry == nil {
                Button("交付 \(delivery.recordIDs.count) 张") { open(.deliver(delivery)) }
                    .buttonStyle(ObiActionStyle(primary: true)).entryTransition()
            }
            Button("新委托") { open(.newOrder(person)) }.buttonStyle(ObiActionStyle(primary: false))
            if !person.openOrders.isEmpty {
                Button("导出") { exportPerson = person }.buttonStyle(ObiActionStyle(primary: false))
                    .accessibilityLabel("导出 \(person.name) 的委托清单").entryTransition()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(waiting)
        .ledgerAnimation(value: delivery?.recordIDs)
        if let entry { TradeQueueRow(entry: entry, showSummary: false, openPending: showPending).entryTransition() }
    }

    private func orderRows(_ person: ReservePerson, _ order: ReserveOrder) -> some View {
        Group {
            ReserveOrderHeader(order: order, waiting: waiting, edit: { open(.order(person, order)) },
                               add: { open(.add(person, order)) })
                .listRowSeparator(.visible, edges: .top)
            ReserveSectionRows(items: order.items, records: records, covers: covers,
                               lastSynced: model.lastSynced, showsProfit: showsProfit) { item, grouped in
                let target = ReserveTarget(personID: person.id, orderID: order.id, name: person.name, item: item)
                let record = records.first { item.recordID != nil && $0.id == item.recordID }
                ReserveItemRow(target: target, grouped: grouped,
                               gain: showsProfit ? ReserveProfit(item, record: record, sales: model.tables.sales) : nil,
                               record: record,
                               covers: covers, lastSynced: model.lastSynced, waiting: waiting,
                               open: { open(.item(target)) }, toggle: { toggle(target) }, delete: { delete(target) })
            }
        }
    }
}

struct ReserveGroupedRows<Item: ReserveArtistEntry & Identifiable, Row: View>: View {
    let items: [Item]
    /// 紧跟在卡片上沿后面时收掉标头上方的空白。
    var leads = false
    @ViewBuilder let row: (Item, Bool) -> Row

    var body: some View {
        let groups = ReserveRules.group(items)
        let last = groups.last?.items.last?.id
        ForEach(groups, id: \.artist) { group in
            let tight = leads && group.artist == groups.first?.artist
            if items.count > 1 {
                HStack(spacing: 6) {
                    ObiIcon("person", 14)
                    Text(group.label).lineLimit(1).monospacedDigit().contentTransition(.opacity)
                }
                .obiType(.caption, .semibold).foregroundStyle(ObiInk.muted)
                .frame(maxWidth: .infinity, minHeight: tight ? 18 : 28, alignment: .bottomLeading)
                .listRowInsets(.top, tight ? 0 : 10).listRowInsets(.bottom, 0)
                .listRowSeparator(.hidden, edges: .bottom)
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                .accessibilityAddTraits(.isHeader).entryTransition()
            }
            // 分隔线画在两位艺人之间，标头和自己的专辑连在一起。
            ForEach(group.items) { item in
                row(item, items.count > 1)
                    .listRowSeparator(items.count > 1 && item.id == group.items.first?.id ? .hidden : .automatic, edges: .top)
                    // 整张卡片的最后一行不画底线。后面还有内容时，由下一行自己画顶线。
                    .listRowSeparator(item.id == last ? .hidden : .automatic, edges: .bottom)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            }
        }
    }
}

struct ReserveHistory<Rows: View>: View {
    let title: String
    @ViewBuilder let rows: () -> Rows
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    var body: some View {
        if reduceMotion {
            Button {
                // 原生列表折叠自带位移动画，减少动态效果时让相邻行直接到位。
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                ObiHaptics.tick()
                withTransaction(transaction) { expanded.toggle() }
            } label: {
                HStack {
                    Text(title)
                    Spacer()
                    Image(systemName: expanded ? "chevron.down" : "chevron.forward")
                        .obiType(.caption, .semibold)
                        .foregroundStyle(ObiInk.muted)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "已展开" : "已收起")
            .listRowSeparator(.visible, edges: .top).listRowSeparator(.hidden, edges: .bottom)
            if expanded { rows() }
        } else {
            DisclosureGroup(isExpanded: $expanded) {
                rows().entryTransition()
            } label: {
                Text(title).contentTransition(.opacity)
                    .listRowSeparator(.visible, edges: .top).listRowSeparator(.hidden, edges: .bottom)
            }
            .ledgerAnimation(value: expanded)
            .ledgerAnimation(value: title)
        }
    }
}
