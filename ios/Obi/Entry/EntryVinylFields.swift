// 用原生菜单呈现黑胶的可选尺寸、转速和 Goldmine 分级。
import ObiCore
import ObiEntry
import SwiftUI

struct EntryVinylFields: View {
    let model: RecordEntryModel
    let focus: FocusState<EntryAnchor?>.Binding

    @State private var color: String

    init(model: RecordEntryModel, focus: FocusState<EntryAnchor?>.Binding) {
        self.model = model
        self.focus = focus
        _color = State(initialValue: model.draft.vinyl?["color"]?.stringValue ?? "")
    }

    var body: some View {
        Menu {
            ForEach(VINYL_SIZES, id: \.self) { size in
                Button { toggle("size", size) } label: {
                    option(size + "″", selected: vinylSize(model.draft.vinyl, model.draft.releaseInfo) == size)
                }
            }
        } label: {
            selection("尺寸", value: vinylSize(model.draft.vinyl, model.draft.releaseInfo).whenFilled.map { $0 + "″" })
        }
        Menu {
            ForEach(VINYL_SPEEDS, id: \.value) { speed in
                Button { toggle("speed", speed.value) } label: {
                    option(speed.label, selected: value("speed") == speed.value)
                }
            }
        } label: {
            selection("转速", value: VINYL_SPEEDS.first { $0.value == value("speed") }?.label)
        }
        TextField("彩胶（颜色，黑色不填）", text: $color)
            .accessibilityLabel("彩胶（颜色，黑色不填）")
            .entryInputFocus(focus, at: .vinylColor)
            .onChange(of: color) { _, value in
                if self.value("color") != value { update("color", value) }
            }
        grade("唱片品相", key: "mediaGrade")
        grade("封套品相", key: "sleeveGrade")
        Text("品相按 Goldmine 分级：M 全新未拆 · NM 近全新 · VG+ 轻微痕迹 · VG 明显痕迹 · G 磨损重")
            .obiType(.control).foregroundStyle(.secondary)
    }

    private func grade(_ title: String, key: String) -> some View {
        Picker(title, selection: Binding(get: { value(key) }, set: { update(key, $0) })) {
            ForEach(GRADES, id: \.value) { Text($0.label).tag($0.value).accessibilityHint($0.hint) }
            Text("未评").tag("")
        }
        .obiMenuRow(title)
    }

    private func selection(_ title: String, value: String?) -> some View {
        LabeledContent(title, value: value ?? "—")
    }

    @ViewBuilder private func option(_ title: String, selected: Bool) -> some View {
        if selected { Label(title, systemImage: "checkmark") }
        else { Text(title) }
    }

    private func value(_ key: String) -> String { model.draft.vinyl?[key]?.stringValue ?? "" }
    private func toggle(_ key: String, _ next: String) { update(key, value(key) == next ? "" : next) }
    private func update(_ key: String, _ next: String) {
        let old = model.draft.vinyl ?? .object([])
        model.setVinyl(old.replacingField(key, with: .string(next)))
    }
}
