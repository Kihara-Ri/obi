// 一个 MCP 连接：标题行点开后先是操作，再是活动、权限和来源。对应网页 McpConnection。
import ObiSync
import SwiftUI

struct MCPConnectionRow: View {
    enum Action { case scopes([String]), rotate, revoke }
    let model: LedgerModel
    let access: MCPAccess
    let item: MCPAccess.Connection
    var inGroup = false
    let opened: Bool
    let toggle: () -> Void
    let act: (Action) -> Void
    @State private var editing = false
    @State private var shown: String?

    private var subtitle: String {
        let source = switch item.idleReason {
        case "superseded": "已有更新的授权"
        case "unused": "闲置"
        default: item.grant == nil ? (item.mcpOnly == true ? "仅 MCP" : "MCP 与 API")
            : item.grant?.resource?.hasSuffix("/api") == true ? "iOS 应用" : "网页授权"
        }
        let used = item.lastUsed.map { MCPAccess.ago($0) } ?? (item.idleReason.isEmpty ? nil : "未见使用")
        return [source, used].compactMap(\.self).joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button(action: toggle) {
                HStack(spacing: 10) {
                    if !inGroup { MCPMark(text: item.mark, token: item.grant == nil) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(inGroup ? MCPConnectionRow.stamp(item.created) + " 批准" : item.name).bold()
                        Text(subtitle).obiType(.caption)
                    }.multilineTextAlignment(.leading)
                    Spacer()
                    Text(access.level(item.scopes)).obiType(.caption)
                    Image(systemName: "chevron.right").rotationEffect(.degrees(opened ? 90 : 0))
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityValue(opened ? "已展开" : "已收起")
            if opened { detail.transition(.opacity) }
        }.ledgerAnimation(value: editing).ledgerAnimation(value: shown)
            .onChange(of: opened) { _, open in if !open { editing = false; shown = nil } }
    }

    @ViewBuilder private var detail: some View {
        HStack(spacing: 18) {
            if item.editable { Button(editing ? "取消" : "改权限") { editing.toggle() } }
            if item.editable, let gap = access.gap(item.scopes) {
                Button("补齐 \(gap.missing.count) 项") { act(.scopes(gap.level.scopes)) }
            }
            if item.grant == nil { Button("更换令牌") { act(.rotate) } }
            Spacer()
            Button("撤销连接") { act(.revoke) }.foregroundStyle(ObiInk.red)
        }.foregroundStyle(ObiInk.link).frame(minHeight: 44)
        if item.editable, let gap = access.gap(item.scopes) {
            Text("比\(gap.level.label)少：" + gap.missing.map(access.label).joined(separator: "、")).obiType(.caption)
        }
        if editing {
            MCPForm(access: access, existing: item) { _, scopes in act(.scopes(scopes)) }.transition(.opacity)
        }
        OperationActivity(model: model, connection: item.id)
        section("可写", item.scopes.filter(access.writes))
        section("只读", item.scopes.filter { !access.writes($0) })
        if item.created > 0 { Text((item.grant == nil ? "签发于 " : "批准于 ") + MCPConnectionRow.stamp(item.created)) }
        if let grant = item.grant {
            Text(grant.expiresAt.map { MCPConnectionRow.stamp($0) + " 到期" } ?? "允许至撤销")
            fold("source", "回调来源", grant.source ?? "查看", grant.redirectUri)
        }
    }

    @ViewBuilder private func section(_ title: String, _ scopes: [String]) -> some View {
        if !scopes.isEmpty {
            fold(title, title, "\(scopes.count) 项", scopes.map(access.label).joined(separator: " · "))
        }
    }

    @ViewBuilder private func fold(_ key: String, _ title: String, _ value: String, _ text: String) -> some View {
        Button { shown = shown == key ? nil : key } label: {
            HStack {
                Text(title)
                Spacer()
                Text(value).foregroundStyle(key == "可写" ? ObiInk.warning : ObiInk.text)
                Image(systemName: "chevron.down").rotationEffect(.degrees(shown == key ? 180 : 0))
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityValue(shown == key ? "已展开" : "已收起")
        if shown == key { Text(text).obiType(.caption).textSelection(.enabled).transition(.opacity) }
    }

    static func stamp(_ seconds: Double) -> String {
        Date(timeIntervalSince1970: seconds).formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
    }
}

/// 图标只认服务端按已验证回调来源给的标记，不按自报名称。对应网页 McpMark。
struct MCPMark: View {
    private static let logos: [String: WebIcon] = ["iOS": .apple, "CL": .claude, "GPT": .openai]
    let text: String
    var token = false
    var body: some View {
        let ink = token ? ObiInk.green : ObiInk.violet
        Group {
            if !token, let logo = Self.logos[text] { ObiIcon(.web(logo), 19) }
            else { Text(text).obiType(.caption, .semibold) }
        }
            .foregroundStyle(ink).frame(width: 32, height: 32)
            .background(ink.opacity(0.16), in: Circle()).accessibilityHidden(true)
    }
}
