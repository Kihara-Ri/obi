// 检索状态一行：图形加一句话，已确认时带来源链接。对照 ReleaseLookupSection.css 的 .lookup-status-line。
import SwiftUI

struct EntryStatusLine: View {
    enum Mark { case checking, bound, entry, choosing, attention }
    let mark: Mark
    let status: String
    var source: (name: String, url: URL)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if mark == .checking { ProgressView().controlSize(.small).accessibilityHidden(true) }
            else if mark != .choosing { badge }
            if let source {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) { Text(status + " ·"); link(source) }.fixedSize()
                    VStack(alignment: .leading) { Text(status); link(source) }
                }
            } else {
                Text(status)
            }
        }
        .obiType(.filter).foregroundStyle(mark == .bound || mark == .entry ? ObiInk.text : ObiInk.muted)
        .contentTransition(.opacity)
        .ledgerAnimation(value: status)
    }

    private func link(_ source: (name: String, url: URL)) -> some View {
        entrySourceLink(source).fontWeight(.semibold).buttonStyle(.borderless)
    }

    /// 形状和颜色一起区分状态。
    private var badge: some View {
        let glyph: ObiGlyph = mark == .bound ? "checkmark" : mark == .entry ? .web(.pen) : "exclamationmark"
        return ObiIcon(glyph, 12).foregroundStyle(mark == .entry ? ObiInk.link : ObiInk.panel)
            .frame(width: 18, height: 18)
            .background(mark == .bound ? ObiInk.green : mark == .entry ? ObiInk.yellow.opacity(0.24) : ObiInk.warning, in: Circle())
            .alignmentGuide(.firstTextBaseline) { $0.height * 0.76 }
    }
}
