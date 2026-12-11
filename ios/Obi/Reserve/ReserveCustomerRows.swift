// 委托汇总数字、客户入口和委托入口，对照 web/src/pages/{ReservationCard,ReservationsPage}.tsx。
import ObiReserve
import SwiftUI

struct ReserveCustomerSummary: View {
    let active: Int
    let wanted: Int
    let found: Int

    var body: some View {
        HStack(alignment: .top) {
            statistic(active, label: "进行中客户")
            statistic(wanted, label: "待找")
            statistic(found, label: "已找到")
        }
        .accessibilityElement(children: .contain)
        .ledgerAnimation(value: [active, wanted, found])
    }

    private func statistic(_ count: Int, label: String) -> some View {
        VStack(spacing: 4) {
            Text(count, format: .number).font(.title2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary).contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(count.formatted())
    }
}

struct ReserveCustomerHeader: View {
    let person: ReservePerson
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(person.name).font(.headline.weight(.semibold)).foregroundStyle(.primary)
                    Text(person.openOrders.isEmpty ? "没有进行中的委托" : "进行中 \(person.openOrders.count) 次委托")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if !person.items.isEmpty {
                        Text("累计 \(person.items.count) 张").font(.caption).foregroundStyle(.tertiary).entryTransition()
                    }
                    if !person.note.isEmpty {
                        Text(person.note).font(.caption).foregroundStyle(.tertiary).entryTransition()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !person.openOrders.isEmpty {
                    HStack {
                        badge("待找", count: person.items.count { $0.status == .wanted })
                        badge("已找到", count: person.items.count { $0.status == .found })
                    }
                    .entryTransition()
                }
            }
            ReserveRowChevron()
        }
        .contentShape(Rectangle())
        .contentTransition(.opacity)
        .ledgerAnimation(value: person)
        .ledgerAnimation(value: typeSize)
    }

    private func badge(_ label: String, count: Int) -> some View {
        Text("\(label) \(count)")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(.quaternary, in: Capsule())
            .contentTransition(.numericText())
    }
}

struct ReserveOrderHeader: View {
    let order: ReserveOrder

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("委托 " + ReserveRules.workDate(order.createdAt))
                    .font(.headline.weight(.semibold)).foregroundStyle(.primary)
                let detail = ReservePresentation.orderDetail(order)
                if !detail.isEmpty {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary).entryTransition()
                }
                Text("已找到 \(order.found + order.delivered) 张，共 \(order.items.count) 张")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ReserveRowChevron()
        }
        .contentShape(Rectangle())
        .contentTransition(.opacity)
        .ledgerAnimation(value: order)
    }
}

private struct ReserveRowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary).accessibilityHidden(true)
    }
}
