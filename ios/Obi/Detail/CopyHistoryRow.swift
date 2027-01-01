// 流转记录单行。金色线段只表示实际天数，灰线保留文字和点击空间。
import SwiftUI
import ObiTrade
import ObiCore

/// 实心点是现在这一步，虚线点是接下来的，删除线是已撤销的。
struct CopyHistoryRow: View {
    let step: CopyHistoryStep
    let today: String
    let gap: HistoryInterval?
    let now: Bool
    let last: Bool
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 28
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let quiet = step.next || step.undone
        let line = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                dot
                VStack(alignment: .leading, spacing: 2) {
                    line {
                        HStack(spacing: 8) {
                            Text(step.title).strikethrough(step.undone).fontWeight(quiet ? .medium : .semibold)
                                .foregroundStyle(quiet ? ObiInk.muted : ObiInk.text).fixedSize(horizontal: false, vertical: true)
                            if step.undone { Text("已撤销").obiType(.caption).foregroundStyle(ObiInk.muted).fixedSize() }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 4) {
                            Text(step.next ? (gap?.label ?? "") : step.date.isEmpty ? "日期待补" : LedgerDate.day(step.date, today: today))
                                .foregroundStyle(step.next ? ObiInk.highlight : ObiInk.muted)
                                .contentTransition(.numericText())
                            if !step.undone, step.source != nil { Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true) }
                        }
                        .obiType(.caption).foregroundStyle(ObiInk.muted).fixedSize()
                    }
                    .obiType(.body).frame(minHeight: side)
                    if gap?.transit != true && !step.details.isEmpty {
                        // 每项内部不断开，只在两项之间换行。
                        TagLines(gap: 4) {
                            ForEach(step.details.indices, id: \.self) { index in
                                Text((index > 0 ? "　" : "") + step.details[index])
                            }
                        }
                        .obiType(.caption).foregroundStyle(ObiInk.muted)
                    }
                }
                .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, gap == nil ? (last ? 2 : 14) : 0)
            .background(alignment: .topLeading) {
                if (!last || gap != nil) && !(step.next && gap != nil) {
                    CopyHistoryLine().stroke(ObiInk.strongLine, style: StrokeStyle(lineWidth: 2, dash: step.next ? [4, 4] : []))
                        .frame(width: 2).padding(.top, side).padding(.leading, side / 2 - 1).entryTransition()
                }
            }
            .contentShape(Rectangle())
            if step.next, let gap {
                CopyHistoryLine()
                    .stroke(ObiInk.link, style: StrokeStyle(lineWidth: 4, dash: [5, 3]))
                    .frame(width: side, height: gap.length)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                    .accessibilityHidden(true)
                    .entryTransition()
            } else if let gap {
                HStack(spacing: 10) {
                    Capsule().fill(ObiInk.link).frame(width: 4, height: gap.length)
                        .frame(width: side)
                    Text(gap.label).obiType(.caption, .medium).monospacedDigit().foregroundStyle(ObiInk.highlight)
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                .padding(.vertical, 6)
                .background(alignment: .leading) {
                    if !last { ObiInk.strongLine.frame(width: 2).padding(.leading, side / 2 - 1) }
                }
                .entryTransition()
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(now ? .isSelected : [])
    }

    private var dot: some View {
        ObiIcon(icon, 15).foregroundStyle(now ? ObiInk.panel : ObiInk.muted)
            .frame(width: side, height: side)
            .background(now ? ObiInk.text : step.next || step.undone ? .clear : ObiInk.panel, in: .circle)
            .overlay {
                Circle().strokeBorder(now ? ObiInk.text : ObiInk.strongLine,
                                      style: StrokeStyle(lineWidth: 1.5, dash: step.next || step.undone ? [3, 3] : []))
            }
            .ledgerAnimation(value: now)
            .accessibilityHidden(true)
    }

    private var icon: ObiGlyph {
        switch step.kind {
        case .buy: .web(.moduleReceipt)
        case .send: .web(.modulePlane)
        case .arrive, .move: .web(.box)
        case .trash: "trash"
        case .sold: .web(.moduleTag)
        case .ship: .web(.moduleTruck)
        case .received, .wait: "checkmark"
        case .back: .web(.refund)
        case .refund: "arrow.uturn.backward"
        }
    }
}

private struct CopyHistoryLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { $0.move(to: CGPoint(x: rect.midX, y: 0)); $0.addLine(to: CGPoint(x: rect.midX, y: rect.maxY)) }
    }
}
