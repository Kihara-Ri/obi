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

    var body: some View {
        if doc.people.isEmpty {
            Section {
                ReserveEmpty(orders: true, waiting: waiting) { open(.newOrder(nil)) }
                    .listRowBackground(Color.clear).entryTransition()
            }
        } else {
            Section {
                ReserveCustomerSummary(active: doc.activeCount, wanted: doc.wantedCount, found: doc.foundCount)
                    .entryTransition()
            }
            ForEach(doc.customers) { person in
                Section {
                    Button {
                        open(.person(person))
                    } label: {
                        ReserveCustomerHeader(person: person)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("编辑客户")
                    ForEach(person.openOrders) { order in orderRows(person, order) }
                    if !person.completedOrders.isEmpty {
                        ReserveHistory(title: "已完成 \(person.completedOrders.count) 次委托") {
                            ForEach(person.completedOrders) { order in orderRows(person, order) }
                        }
                        .entryTransition()
                    }
                    Button("新委托", icon: .web(.plus)) { open(.newOrder(person)) }.disabled(waiting)
                    if !person.openOrders.isEmpty {
                        Button("导出委托清单", icon: "square.and.arrow.up") { exportPerson = person }.entryTransition()
                    }
                    if let delivery = ReserveDelivery(person, records: records) {
                        let queue = TradeQueuePresentation(model.pending)
                        if let entry = delivery.recordIDs.compactMap({ queue.entry(forCopy: $0) }).first {
                            TradeQueueRow(entry: entry, showSummary: false, openPending: showPending).entryTransition()
                        } else {
                            Button("交付 \(delivery.recordIDs.count) 张", icon: .web(.box)) {
                                open(.deliver(delivery))
                            }
                            .disabled(waiting)
                            .entryTransition()
                        }
                    }
                }
            }
        }
    }

    private func orderRows(_ person: ReservePerson, _ order: ReserveOrder) -> some View {
        Group {
            Button {
                open(.order(person, order))
            } label: {
                ReserveOrderHeader(order: order)
            }
            .buttonStyle(.plain)
            .accessibilityHint("编辑这次委托")
            ReserveGroupedRows(items: order.items) { item, grouped in
                let target = ReserveTarget(personID: person.id, orderID: order.id, name: person.name, item: item)
                ReserveItemRow(target: target, grouped: grouped,
                               record: records.first { item.recordID != nil && $0.id == item.recordID },
                               covers: covers, lastSynced: model.lastSynced, waiting: waiting,
                               open: { open(.item(target)) }, toggle: { toggle(target) }, delete: { delete(target) })
            }
            if order.isOpen {
                Button("添加专辑", icon: .web(.plus)) { open(.add(person, order)) }.disabled(waiting)
            }
        }
    }
}

struct ReserveGroupedRows<Item: ReserveArtistEntry & Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item, Bool) -> Row

    var body: some View {
        ForEach(ReserveRules.group(items), id: \.artist) { group in
            if items.count > 1 {
                HStack(spacing: 6) {
                    ObiIcon("person", 14)
                    Text(group.label).lineLimit(1).monospacedDigit().contentTransition(.opacity)
                }
                .obiType(.caption, .semibold).foregroundStyle(ObiInk.muted)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .bottomLeading)
                .listRowInsets(.top, 10).listRowInsets(.bottom, 0)
                .listRowSeparator(.hidden, edges: .bottom)
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                .accessibilityAddTraits(.isHeader).entryTransition()
            }
            // 分隔线画在两位艺人之间，标头和自己的专辑连在一起。
            ForEach(group.items) { item in
                row(item, items.count > 1)
                    .listRowSeparator(items.count > 1 && item.id == group.items.first?.id ? .hidden : .automatic, edges: .top)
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
            if expanded { rows() }
        } else {
            DisclosureGroup(isExpanded: $expanded) {
                rows().entryTransition()
            } label: {
                Text(title).contentTransition(.opacity)
            }
            .ledgerAnimation(value: expanded)
            .ledgerAnimation(value: title)
        }
    }
}
