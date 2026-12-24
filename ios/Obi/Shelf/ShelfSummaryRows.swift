// 库存汇总、组头和空态，对照 web/src/pages/{ShelfSummary,ShelfResults}.tsx。
import ObiShelf
import SwiftUI

struct ShelfSummaryRows: View {
    let results: ShelfResults
    let acquisition: Bool
    let circulation: Bool
    let overseas: Bool
    @Binding var filter: ShelfFilter

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if acquisition {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ShelfPresentation.costTitle(circulation: circulation, count: results.totals.count))
                        .webSize(WebMetric.caption).foregroundStyle(ObiInk.muted)
                    costText(results.totals.formattedCost)
                        .webSize(WebMetric.total, WebWeight.total).monospacedDigit()
                        .foregroundStyle(ObiInk.text)
                        .accessibilityLabel(results.totals.knownCost == nil ? "成本待补" : results.totals.formattedCost)
                }
                .contentTransition(.opacity)
                .entryTransition()
                if results.totals.missingCostCount > 0 {
                    Text(ShelfPresentation.costMissing(results.totals.missingCostCount))
                        .obiType(.metadata).foregroundStyle(ObiInk.faint)
                        .contentTransition(.opacity).entryTransition()
                }
            } else {
                Text("专辑").obiType(.caption).foregroundStyle(ObiInk.muted)
                Text(ShelfPresentation.count(results.totals.count)).webSize(WebMetric.total, WebWeight.total)
                    .contentTransition(.numericText()).entryTransition()
            }
            if results.reviewCount > 0 {
                Divider().padding(.horizontal, -8).padding(.top, 16)
                reviewButton.buttonStyle(.plain).padding(.horizontal, -8)
            }
            if circulation && overseas {
                Text("✈ 勾选多张可打包为一趟运输").padding(.top, 12)
                    .obiType(.caption).foregroundStyle(ObiInk.faint).entryTransition()
            }
        }
        .obiType(.control).foregroundStyle(ObiInk.text).frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, WebMetric.summaryX + 1).padding(.vertical, WebMetric.summaryY + 1).obiPanel(WebMetric.summaryRadius)
        .ledgerAnimation(value: results.totals)
        .ledgerAnimation(value: results.reviewCount)
        .ledgerAnimation(value: results.filter)
        .ledgerAnimation(value: acquisition)
        .ledgerAnimation(value: circulation)
        .ledgerAnimation(value: overseas)
    }

    private var reviewButton: some View {
        let active = results.filter == .review
        return Button {
            filter = active ? .all : .review
        } label: {
            HStack {
                Circle().fill(ObiInk.warning).frame(width: 7, height: 7)
                Text("\(Text(String(results.reviewCount)).bold()) 张未核对版本")
                    .contentTransition(.numericText())
                Spacer(minLength: 8)
                ZStack(alignment: .trailing) {
                    Text(ShelfPresentation.reviewAction(active: false) + " ›")
                        .opacity(active ? 0 : 1)
                        .accessibilityHidden(active)
                    Text(ShelfPresentation.reviewAction(active: true))
                        .opacity(active ? 1 : 0)
                        .accessibilityHidden(!active)
                }
                .obiType(.filter, .semibold).foregroundStyle(ObiInk.link)
                .fixedSize(horizontal: true, vertical: false)
                .animation(LedgerMotion.fade, value: active)
            }.padding(.horizontal, 8).frame(minHeight: 29)
                .background(active ? ObiInk.track : .clear, in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }
        .accessibilityAddTraits(active ? .isSelected : [])
        .entryTransition()
    }
}

struct ShelfGroupHeader: View {
    let section: ShelfSection
    let acquisition: Bool

    var body: some View {
        if let title = section.title {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).obiType(.control, .semibold).foregroundStyle(ObiInk.text)
                    Text(ShelfPresentation.count(section.totals.count))
                        .obiType(.caption).foregroundStyle(ObiInk.faint)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText())
                }
                if case .artist = section.id, acquisition {
                    if section.totals.knownCost != nil {
                        costText("总成本 " + section.totals.formattedCost)
                    }
                    if section.totals.missingCostCount > 0 {
                        Text("\(section.totals.missingCostCount) 张成本待补").contentTransition(.opacity)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .entryTransition()
            .ledgerAnimation(value: section.totals)
        }
    }
}

private func costText(_ text: String) -> some View {
    Text(text)
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.numericText())
}

struct ShelfEmptyRows: View {
    let state: ShelfEmptyPresentation
    let icon: String
    var canAdd = true
    var local = false
    let clear: () -> Void

    var body: some View {
        VStack(spacing: 13) {
            Image(systemName: icon).obiType(.page).foregroundStyle(ObiInk.faint).accessibilityHidden(true)
            Text(state.title).obiType(.body, .semibold).foregroundStyle(ObiInk.text)
            if let title = state.resetTitle {
                if title == "清除搜索" { Text("试试其他关键词。") }
                if title == "看全部介质" { Text("换到另一边库存，或看全部介质。") }
                switch state.title {
                case "库存是空的": Text(local ? "记录一次买入，专辑资料按实物填写。" : "记录一次买入，封面会自动从公开音乐资料库抓取。")
                case "海外库存是空的": Text("录入在海外买入的专辑，或把国内库存调回海外。")
                case "从第一张专辑开始": Text("只需填写专辑名和艺人，其他资料可以慢慢补。")
                default: EmptyView()
                }
                if title != "＋ 添加专辑" || canAdd {
                    Button(title, action: clear).buttonStyle(ObiActionStyle(primary: title == "＋ 添加专辑"))
                }
            }
        }
        .obiType(.control).foregroundStyle(ObiInk.muted)
        .frame(maxWidth: .infinity).padding(.vertical, 68)
        .entryTransition().ledgerAnimation(value: state).ledgerAnimation(value: icon)
    }
}
