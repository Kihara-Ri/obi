// 黑胶的可选尺寸、转速、彩胶和 Goldmine 分级，对照 web/src/forms/record/VinylFields.tsx。
import ObiCore
import ObiEntry
import SwiftUI

struct EntryVinylFields: View {
    let model: RecordEntryModel
    let focus: FocusState<EntryAnchor?>.Binding

    @State private var color: String
    @Environment(\.dynamicTypeSize) private var size

    init(model: RecordEntryModel, focus: FocusState<EntryAnchor?>.Binding) {
        self.model = model
        self.focus = focus
        _color = State(initialValue: model.draft.vinyl?["color"]?.stringValue ?? "")
    }

    var body: some View {
        choice("尺寸", options: VINYL_SIZES.map { ($0, $0 + "″") },
               value: vinylSize(model.draft.vinyl, model.draft.releaseInfo)) { toggle("size", $0) }
        choice("转速", options: VINYL_SPEEDS.map { ($0.value, $0.label) }, value: value("speed")) { toggle("speed", $0) }
        TextField("彩胶（颜色，黑色不填）", text: $color)
            .accessibilityLabel("彩胶（颜色，黑色不填）")
            .entryInputFocus(focus, at: .vinylColor)
            .onChange(of: color) { _, value in
                if self.value("color") != value { update("color", value) }
            }
            .entryBox()
        grade("唱片品相", key: "mediaGrade")
        grade("封套品相", key: "sleeveGrade")
        Text("品相按 Goldmine 分级：M 全新未拆 · NM 近全新 · VG+ 轻微痕迹 · VG 明显痕迹 · G 磨损重")
            .obiType(.detail).foregroundStyle(ObiInk.muted)
    }

    private func grade(_ title: String, key: String) -> some View {
        choice(title, options: GRADES.map { ($0.value, $0.label) } + [("", "未评")], value: value(key)) { update(key, $0) }
    }

    private func choice(_ title: String, options: [(value: String, label: String)], value: String,
                        pick: @escaping (String) -> Void) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Text(title).obiType(.filter, .semibold).foregroundStyle(ObiInk.text)
                .frame(width: size.isAccessibilitySize ? nil : 56, alignment: .leading)
            EntryChoice(title: title, options: options, selection: value, pick: pick)
        }
    }

    private func value(_ key: String) -> String { model.draft.vinyl?[key]?.stringValue ?? "" }
    private func toggle(_ key: String, _ next: String) { update(key, value(key) == next ? "" : next) }
    private func update(_ key: String, _ next: String) {
        let old = model.draft.vinyl ?? .object([])
        model.setVinyl(old.replacingField(key, with: .string(next)))
    }
}
