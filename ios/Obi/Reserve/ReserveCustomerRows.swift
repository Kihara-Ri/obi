// 委托汇总数字、客户入口和委托入口，对照 web/src/pages/{ReservationCard,ReservationsPage}.tsx。
import ObiCore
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
            Text(count, format: .number).obiType(.page, .semibold).monospacedDigit()
                .foregroundStyle(ObiInk.text).contentTransition(.numericText())
            Text(label).obiType(.caption).foregroundStyle(ObiInk.muted)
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

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(person.name).obiType(.page, .semibold).foregroundStyle(ObiInk.text)
                Text((person.openOrders.isEmpty ? "没有进行中的委托" : "进行中 \(person.openOrders.count) 次委托")
                     + (person.items.isEmpty ? "" : " · 累计 \(person.items.count) 张"))
                    .obiType(.caption).monospacedDigit().foregroundStyle(ObiInk.muted)
                if !person.note.isEmpty {
                    Text(person.note).obiType(.caption).foregroundStyle(ObiInk.faint).entryTransition()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ReserveRowChevron()
        }
        .contentShape(Rectangle())
        .contentTransition(.opacity)
        .ledgerAnimation(value: person)
    }
}

/// 点标题编辑这次委托，右边的「添加」往里加专辑，两个入口互不触发。
struct ReserveOrderHeader: View {
    let order: ReserveOrder
    let waiting: Bool
    let edit: () -> Void
    let add: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button(action: edit) { title }.buttonStyle(.plain).accessibilityHint("编辑这次委托")
                if order.isOpen {
                    Button(action: add) {
                        HStack(spacing: 4) { ObiIcon(.web(.plus), 14); Text("添加") }
                            .obiType(.control, .medium).foregroundStyle(ObiInk.text)
                            .padding(.horizontal, 12).frame(minHeight: 34).obiPanel(10, fill: ObiInk.track)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(waiting).accessibilityLabel("添加专辑").entryTransition()
                }
            }
            ReserveProgress(delivered: order.delivered, found: order.found, total: order.items.count)
            HStack(spacing: 16) {
                legend("已交付", order.delivered, fill: ObiInk.green)
                legend("已找到", order.found, fill: ObiInk.green.opacity(0.4))
                legend("待找", order.items.count - order.delivered - order.found, fill: nil)
            }
            let money = ReservePresentation.orderMoney(order)
            if !money.isEmpty {
                Text(money).obiType(.caption).monospacedDigit().foregroundStyle(ObiInk.muted).entryTransition()
            }
        }
        .contentTransition(.opacity)
        .ledgerAnimation(value: order)
    }

    /// 进度条三段的图例就是张数本身；圆点实心 / 半实 / 空心，与条上三段对应。
    private func legend(_ label: String, _ count: Int, fill: Color?) -> some View {
        HStack(spacing: 5) {
            Circle().fill(fill ?? .clear).strokeBorder(fill == nil ? ObiInk.muted : .clear, lineWidth: 1)
                .frame(width: 8, height: 8)
            Text("\(label) \(Text("\(count)").foregroundStyle(ObiInk.text).fontWeight(.semibold))")
                .monospacedDigit().contentTransition(.numericText())
        }
        .obiType(.caption).foregroundStyle(ObiInk.muted).accessibilityElement(children: .combine)
    }

    private var title: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("委托 " + LedgerDate.day(order.createdAt))
                    .obiType(.body, .semibold).foregroundStyle(ObiInk.text)
                let detail = ReservePresentation.orderDetail(order)
                if !detail.isEmpty {
                    Text(detail).obiType(.caption).foregroundStyle(ObiInk.muted).entryTransition()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ReserveRowChevron()
        }
        .contentShape(Rectangle())
    }
}

/// 已交付为实色，已找到为淡色，与网页 .reserve-bar 一致。
private struct ReserveProgress: View {
    let delivered, found, total: Int

    var body: some View {
        GeometryReader { proxy in
            let unit = proxy.size.width / CGFloat(max(total, 1))
            HStack(spacing: 0) {
                ObiInk.green.frame(width: unit * CGFloat(delivered))
                ObiInk.green.opacity(0.4).frame(width: unit * CGFloat(found))
            }
        }
        .frame(height: 6).background(ObiInk.surface3).clipShape(Capsule())
        .ledgerAnimation(value: [delivered, found, total])
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("已交付 \(delivered) 张，已找到 \(found) 张，共 \(total) 张")
    }
}

private struct ReserveRowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").obiType(.control, .semibold)
            .foregroundStyle(ObiInk.faint).accessibilityHidden(true)
    }
}
