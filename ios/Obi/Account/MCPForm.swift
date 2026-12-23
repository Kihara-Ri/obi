// 签发手工令牌与调整连接共用的权限等级选择。
import SwiftUI

struct MCPForm: View {
    let access: MCPAccess
    private var allowed: [String] { access.allowed }
    let existing: MCPAccess.Connection?
    let save: (String, [String]) -> Void
    @State private var name = ""
    @State private var selected = Set<String>()

    @State private var custom = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if existing == nil {
                TextField("调用方名称", text: $name).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .padding(10).background(ObiInk.track, in: RoundedRectangle(cornerRadius: 10))
            }
            ForEach(access.presets) { preset in
                let checked = !custom && Set(preset.scopes) == selected
                Button {
                    selected = Set(preset.scopes)
                    custom = false
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(preset.label + (preset.id == "assist" ? " · 推荐" : ""))
                            Text(preset.summary).obiType(.caption).foregroundStyle(ObiInk.muted)
                        }
                    } icon: { Image(systemName: checked ? "checkmark.circle.fill" : "circle") }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .foregroundStyle(checked ? ObiInk.link : ObiInk.muted)
                }.accessibilityAddTraits(checked ? .isSelected : [])
            }
            Button { custom = true } label: {
                Label("自定义权限", systemImage: custom ? "checkmark.circle.fill" : "circle")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }.foregroundStyle(ObiInk.link)
            if custom {
                ForEach(access.permissions ?? []) { item in
                    Toggle(isOn: Binding(get: { selected.contains(item.id) }, set: { on in
                        if on { selected.insert(item.id) } else { selected.remove(item.id) }
                    })) {
                        Text(item.label + (item.write ? " · 可写" : ""))
                        Text(item.effect).obiType(.caption).foregroundStyle(ObiInk.muted)
                    }.tint(ObiInk.green).frame(minHeight: 44)
                }
            }
            let title = existing?.name ?? name.trimmingCharacters(in: .whitespacesAndNewlines)
            Button(existing == nil ? "签发令牌" : "保存权限") { save(title, allowed.filter(selected.contains)) }
                .buttonStyle(ObiActionStyle(primary: true))
                .disabled(title.isEmpty || title.count > 40 || selected.isEmpty || !selected.isSubset(of: allowed) || selected == Set(existing?.scopes ?? []))
        }.ledgerAnimation(value: selected).ledgerAnimation(value: custom).onAppear {
            selected = Set(existing?.scopes ?? access.presets.first { $0.id == "assist" }?.scopes ?? [])
            custom = !access.presets.contains { Set($0.scopes) == selected }
        }
    }
}
