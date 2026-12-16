// 与 scopes.ts 保持授权类型及顺序一致。列表模型不接收一次性令牌。
import Foundation
import SwiftUI

struct MCPAccess: Decodable, Equatable {
    var available: Bool
    var reason: String?
    var path: String?
    var scopes: [String]?
    struct Bundle: Decodable, Equatable, Identifiable {
        let id: String
        let label: String
        let scopes: [String]
    }
    var bundles: [Bundle]?
    var presets: [Bundle] {
        (bundles ?? []).filter { !$0.scopes.isEmpty && Set($0.scopes).isSubset(of: allowed) }
    }
    var clients: [Connection]?
    struct Connection: Decodable, Equatable, Identifiable {
        let name: String
        let scopes: [String]
        let createdAt: String?
        let lastUsed: Double?
        var id: String { "client:" + name }
        var created: Double {
            guard let createdAt else { return 0 }
            return ISO8601DateFormatter().date(from: createdAt)?.timeIntervalSince1970 ?? 0
        }
    }

    static let labels = [
        "edition:write": "核对实物版本",
        "copy:write": "保存上架文案",
        "ledger:read": "账本分析",
        "purchase:write": "买入入账",
        "shipment:write": "管理包裹",
        "sale:write": "管理销售",
        "customer:write": "客户与定金",
        "app:ledger": "完整使用账本", "insight:read": "采购评估", "collection:read": "查已购",
        "collection:list": "全库 CD 目录", "inventory:read": "国内实物库存", "listing:read": "上架资料",
        "trading:write": "交易入账", "record:correct": "更正副本标题和版号", "purchase:draft": "记待确认买入",
        "reserve:read": "查委托", "reserve:write": "改委托",
        "catalog:read": "查公开目录", "reserve:add": "添加委托专辑",
        "reserve:edit": "提交委托修改建议", "reserve:repair": "修复委托资料"
    ]
    static let order = ["insight:read", "collection:read", "collection:list", "inventory:read", "listing:read",
                        "trading:write", "record:correct", "purchase:draft", "reserve:read", "reserve:write",
                        "catalog:read", "reserve:add", "reserve:edit", "reserve:repair",
                        "edition:write", "copy:write", "ledger:read", "purchase:write", "shipment:write", "sale:write", "customer:write"]
    var allowed: [String] { Self.order.filter { scopes?.contains($0) == true } }
    func connections() -> [Connection] {
        (clients ?? []).sorted { ($0.lastUsed ?? $0.created) > ($1.lastUsed ?? $1.created) }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if existing == nil {
                TextField("调用方名称", text: $name).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .padding(10).background(ObiInk.track, in: RoundedRectangle(cornerRadius: 10))
            }
            if !access.presets.isEmpty {
                Text("按场景选").bold()
                ForEach(access.presets) { preset in
                    let covered = Set(preset.scopes).isSubset(of: selected)
                    Button {
                        if covered { selected.subtract(preset.scopes) }
                        else { selected.formUnion(preset.scopes) }
                    } label: {
                        Label(preset.label, systemImage: covered ? "checkmark.circle.fill" : "circle")
                            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                            .foregroundStyle(covered ? ObiInk.link : ObiInk.muted)
                    }
                }
            }
            ForEach(allowed, id: \.self) { key in
                Toggle(isOn: Binding(get: { selected.contains(key) }, set: { on in
                    if on { selected.insert(key) } else { selected.remove(key) }
                })) {
                    Text(MCPAccess.labels[key] ?? key)
                    if !key.hasSuffix(":read") && key != "collection:list" { Text("可写").foregroundStyle(ObiInk.warning) }
                }.tint(ObiInk.green).frame(minHeight: 38)
            }
            let title = existing?.name ?? name.trimmingCharacters(in: .whitespacesAndNewlines)
            Button(existing == nil ? "签发令牌" : "保存权限") { save(title, allowed.filter(selected.contains)) }
                .buttonStyle(ObiActionStyle(primary: true))
                .disabled(title.isEmpty || title.count > 40 || selected.isEmpty || !selected.isSubset(of: allowed) || selected == Set(existing?.scopes ?? []))
        }.ledgerAnimation(value: selected).onAppear { selected = Set(existing?.scopes ?? []) }
    }
}
