// 从服务端读取权限等级和选项。列表模型不接收一次性令牌。
import Foundation
import SwiftUI

struct MCPAccess: Decodable, Equatable {
    var available: Bool
    var reason: String?
    var path: String?
    struct Bundle: Decodable, Equatable, Identifiable {
        let id, label, summary: String
        let scopes: [String]
    }
    struct Permission: Decodable, Equatable, Identifiable {
        let id, label, effect: String
        let write: Bool
    }
    var permissions: [Permission]?
    var bundles: [Bundle]?
    var allowed: [String] { (permissions ?? []).map(\.id) }
    var presets: [Bundle] { bundles ?? [] }
    var clients: [Connection]?
    struct Grant: Decodable, Equatable {
        let id: String
        let name: String?
        let scopes: [String]
        let createdAt: Double
        let lastUsed: Double?
        let redirectUri: String
        let expiresAt: Double?
    }
    var grants: [Grant]?
    struct Connection: Decodable, Equatable, Identifiable {
        let name: String
        let scopes: [String]
        let createdAt: String?
        let lastUsed: Double?
        var mcpOnly: Bool?
        var grant: Grant?
        var id: String { grant.map { "grant:" + $0.id } ?? "client:" + name }
        var editable: Bool { grant?.scopes.contains("mcp:connect") ?? true }
        var created: Double {
            if let grant { return grant.createdAt }
            guard let createdAt else { return 0 }
            return ISO8601DateFormatter().date(from: createdAt)?.timeIntervalSince1970 ?? 0
        }
    }
    func level(_ scopes: [String]) -> String {
        if scopes.contains("app:ledger") { return "完整使用账本" }
        return presets.first { Set($0.scopes) == Set(scopes) }?.label ?? (scopes.isEmpty ? "仅连接" : "自定义权限")
    }
    func connections() -> [Connection] {
        let web = (grants ?? []).map { grant in
            Connection(name: grant.name ?? "未署名的客户端", scopes: grant.scopes.filter { $0 != "mcp:connect" },
                       createdAt: nil, lastUsed: grant.lastUsed, grant: grant)
        }
        return ((clients ?? []) + web).sorted { ($0.lastUsed ?? $0.created) > ($1.lastUsed ?? $1.created) }
    }
    static func ago(_ seconds: Double, now: Double = Date().timeIntervalSince1970) -> String {
        let delta = max(0, now - seconds)
        if delta < 60 { return "刚刚" }
        if delta < 3600 { return "\(Int(delta / 60)) 分钟前" }
        if delta < 86400 { return "\(Int(delta / 3600)) 小时前" }
        if delta < 604800 { return "\(Int(delta / 86400)) 天前" }
        return Date(timeIntervalSince1970: seconds).formatted(date: .numeric, time: .omitted)
    }
}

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
                            Text(preset.summary).font(.caption).foregroundStyle(ObiInk.muted)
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
                        Text(item.effect).font(.caption).foregroundStyle(ObiInk.muted)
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
