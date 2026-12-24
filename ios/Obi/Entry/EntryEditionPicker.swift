// 版本说明按网页 release-fields 的标签、别名与分隔符读写。
import Foundation
import ObiEntry
import SwiftUI

struct EntryEditionPicker: View {
    let model: RecordEntryModel
    let focus: FocusState<EntryAnchor?>.Binding

    @State private var extra: String
    @State private var tags: Set<String>

    init(model: RecordEntryModel, focus: FocusState<EntryAnchor?>.Binding) {
        self.model = model
        self.focus = focus
        let edition = EntryEdition(model.edition)
        _extra = State(initialValue: edition.extra)
        _tags = State(initialValue: edition.tags)
    }

    var body: some View {
        ObiWrap(leading: true) {
            ForEach(EntryEdition.options, id: \.label) { option in
                let on = tags.contains(option.label)
                Button(option.label) {
                    var next = tags
                    if on { next.remove(option.label) } else { next.insert(option.label) }
                    ObiHaptics.selection(from: tags, to: next)
                    tags = next
                    publish(tags: next, extra: extra)
                }
                .buttonStyle(ObiChipStyle(on: on))
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("版本标签")
        TextField("其他说明，如 SHM-CD", text: $extra)
            .accessibilityLabel("其他说明，如 SHM-CD")
            .autocorrectionDisabled()
            .entryInputFocus(focus, at: .edition)
            .onChange(of: extra) { _, value in publish(tags: tags, extra: value) }
            .entryBox()
    }

    private func publish(tags: Set<String>, extra: String) {
        let value = EntryEdition.join(tags, extra: extra)
        if value != model.edition { model.setEdition(value) }
    }
}

struct EntryEdition {
    static let options: [(label: String, aliases: [String])] = [
        ("初回限定", ["初回", "初回盤", "初回限定盤", "first press", "first pressing"]),
        ("通常盘", ["通常盤", "通常"]),
        ("限定版", ["limited edition", "limited", "限定", "限定盤"]),
        ("再版", ["reissue", "repress", "re-issue", "再発", "再発盤"]),
        ("重制", ["remastered", "remaster", "リマスター"]),
        ("宣传盘", ["promo", "promotional", "見本盤", "非卖品", "非売品"]),
        ("豪华版", ["deluxe edition", "deluxe"]),
        ("纪念版", ["anniversary edition", "anniversary"]),
    ]

    private(set) var tags = Set<String>()
    let extra: String

    init(_ text: String) {
        var extras: [String] = []
        for part in Self.parts(text, separators: ",，、;；/") {
            if let option = Self.options.first(where: { $0.label == part || $0.aliases.contains(part.lowercased()) }) {
                tags.insert(option.label)
            } else {
                extras.append(part)
            }
        }
        extra = extras.joined(separator: "、")
    }

    static func join(_ tags: Set<String>, extra: String) -> String {
        (options.map(\.label).filter(tags.contains) + parts(extra, separators: ",，、;；")).joined(separator: "、")
    }

    private static func parts(_ text: String, separators: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: separators)).compactMap(\.whenFilled)
    }
}
