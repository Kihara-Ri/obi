// 库存汇总、组头和空态，对照 web/src/pages/{ShelfSummary,ShelfResults}.tsx。
import ObiShelf
import SwiftUI

struct ShelfSummaryRows<Drafts: View>: View {
    let results: ShelfResults
    let acquisition: Bool
    let circulation: Bool
    let overseas: Bool
    @Binding var filter: ShelfFilter
    @ViewBuilder let drafts: () -> Drafts

    var body: some View {
        Section {
            if acquisition {
                LabeledContent(ShelfPresentation.costTitle(circulation: circulation, count: results.totals.count)) {
                    costText(results.totals.formattedCost)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .accessibilityLabel(results.totals.knownCost == nil ? "成本待补" : results.totals.formattedCost)
                }
                .contentTransition(.opacity)
                .entryTransition()
                if results.totals.missingCostCount > 0 {
                    Text(ShelfPresentation.costMissing(results.totals.missingCostCount))
                        .font(.footnote).foregroundStyle(.secondary)
                        .contentTransition(.opacity).entryTransition()
                }
            } else {
                LabeledContent("专辑", value: ShelfPresentation.count(results.totals.count))
                    .contentTransition(.numericText()).entryTransition()
            }
            drafts()
            if results.reviewCount > 0 {
                reviewButton
            }
            if circulation && overseas {
                Label("勾选多张可打包为一趟运输", systemImage: "airplane")
                    .font(.footnote).foregroundStyle(.secondary).entryTransition()
            }
        }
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
                Text(ShelfPresentation.reviewCount(results.reviewCount))
                    .contentTransition(.numericText())
                Spacer(minLength: 8)
                ZStack(alignment: .trailing) {
                    Text(ShelfPresentation.reviewAction(active: false))
                        .opacity(active ? 0 : 1)
                        .accessibilityHidden(active)
                    Text(ShelfPresentation.reviewAction(active: true))
                        .opacity(active ? 1 : 0)
                        .accessibilityHidden(!active)
                }
                .font(.footnote)
                .fixedSize(horizontal: true, vertical: false)
                .animation(LedgerMotion.fade, value: active)
            }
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
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(ShelfPresentation.count(section.totals.count))
                        .font(.subheadline).foregroundStyle(.secondary)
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
    let clear: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(state.title, systemImage: icon)
                .contentTransition(.opacity)
        } actions: {
            if let title = state.resetTitle {
                Button(title, action: clear).entryTransition()
            }
        }
        .entryTransition()
        .ledgerAnimation(value: state)
        .ledgerAnimation(value: icon)
    }
}
