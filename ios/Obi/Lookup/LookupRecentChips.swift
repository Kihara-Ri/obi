// 「最近查过」的一排胶囊和清除，对照 web/src/pages/LookupPage.tsx 的 .lookup-recent。
import ObiCatalog
import SwiftUI

struct LookupRecentChips: View {
    let recent: [String]
    let search: (String) -> Void
    let clear: () -> Void

    var body: some View {
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                LookupHeading("最近查过")
                ObiWrap(gap: 6, leading: true) {
                    ForEach(recent.map(Item.init), id: \.id) { item in
                        Button { search(item.value) } label: {
                            Text(item.value).obiType(.caption).lineLimit(1).foregroundStyle(ObiInk.text)
                                .padding(.horizontal, 10).frame(minHeight: 32)
                                .background(ObiInk.track, in: Capsule()).overlay { Capsule().strokeBorder(ObiInk.line) }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain).entryTransition()
                    }
                    Button("清除", action: clear).buttonStyle(.plain).obiType(.caption).underline()
                        .foregroundStyle(ObiInk.muted).padding(.horizontal, 6).frame(minHeight: 32)
                        .accessibilityLabel("清除最近查询")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .ledgerAnimation(value: recent)
        }
    }

    /// 只差大小写或全半角的词也算两条。
    private struct Item {
        let value: String
        var id: [UInt8] { Array(value.utf8) }
    }
}

/// 查询页各段的小标题。
struct LookupHeading: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).obiType(.caption, .semibold).foregroundStyle(ObiInk.faint).textCase(nil)
            .contentTransition(.numericText()).accessibilityAddTraits(.isHeader)
    }
}
