// 横向滚动的分类胶囊，数字跟在名称后，选中为黄底。对照 web/src/components/ArtistCatalog/ArtistCatalog.css 的 .artist-cat
// 和 pages/ReservationsPage.css 的 .reserve-cat。选项多或长短不一时用它，两三项等宽的用 ObiSegments。
import SwiftUI

struct ObiCategoryBar<Value: Hashable>: View {
    let values: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    let count: (Value) -> String

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(values, id: \.self) { value in
                    let on = selection == value
                    Button {
                        ObiHaptics.selection(from: selection, to: value)
                        selection = value
                    } label: {
                        HStack(spacing: 5) {
                            Text(label(value)).obiType(.body, on ? .semibold : .medium)
                            Text(count(value)).obiType(.caption, .medium).monospacedDigit()
                                .foregroundStyle(on ? ObiInk.black : ObiInk.muted).contentTransition(.numericText())
                        }
                        .foregroundStyle(on ? ObiInk.black : ObiInk.text)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .background(on ? ObiInk.yellow : ObiInk.track, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .ledgerAnimation(value: count(value))
                    .entryTransition()
                }
            }
        }
        .scrollIndicators(.hidden).scrollClipDisabled().scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .ledgerAnimation(value: selection)
        .ledgerAnimation(value: values)
    }
}
