// 高级设置内的 MCP 连接管理。仅主动签发或更换后短暂展示令牌。
import ObiCore
import ObiNetwork
import ObiSync
import SwiftUI

struct MCPSettings: View {
    let model: LedgerModel
    @Environment(\.scenePhase) private var phase
    @State private var access: MCPAccess?
    @State private var how = "Claude Code"
    @State private var opened: String?
    @State private var busy = false
    @State private var failed = false
    @State private var confirm = false
    @State private var pending: [MCPAccess.Connection] = []
    @State private var guide: Bool?
    @State private var rotate = false
    @State private var token = ""
    @State private var copied = ""
    private var list: [MCPAccess.Connection] { access?.connections() ?? [] }
    private var summary: String {
        guard access?.available == true else { return "让 Agent 调用 Obi" }
        guard !list.isEmpty else { return "还没有连接" }
        let activity = list.compactMap(\.lastUsed).max().map { " · \(MCPAccess.ago($0))活动" } ?? ""
        let idle = list.filter { !$0.idleReason.isEmpty }.count
        return "\(list.count) 个连接" + activity + (idle > 0 ? " · \(idle) 个闲置" : "")
    }

    var body: some View {
        let pill = access.map { $0.available ? "可用" : "不可用" }
        AdvancedDisclosure(row: AdvancedRow("MCP 服务", "powerplug", summary, ObiInk.blue, pill), onClose: { opened = nil }) {
            if model.isLocalSample || model.isLocal || model.apiClient == nil { Text("MCP 由服务器提供。连接服务器后，这台手机的账本会并过去，Agent 就能读写。") }
            else if let access, access.available, let origin = model.account?.origin, access.path == "/mcp" {
                OperationActivity(model: model)
                instructions(origin.appendingPathComponent("mcp").absoluteString)
                MCPConnectionList(model: model, access: access, opened: $opened, act: handle, revoke: ask)
                Button(opened == "new" ? "取消" : "签发手工令牌") { toggle("new") }.foregroundStyle(ObiInk.link)
                if opened == "new" {
                    MCPForm(access: access, existing: nil) { name, scopes in
                        change("issue", name: name, scopes: scopes)
                    }.transition(.opacity)
                }
                Link("接入说明 ↗", destination: URL(string: "https://github.com/Kihara-Ri/obi/blob/main/docs/MCP%E6%8E%A5%E5%85%A5.md")!)
                    .foregroundStyle(ObiInk.link)
            } else if let reason = access?.reason { Text(reason) }
            if busy { ProgressView() }
            if failed {
                Text(access == nil ? "暂时无法读取连接列表。" : "操作未确认，请先刷新连接列表。").foregroundStyle(ObiInk.red)
                Button("刷新") { Task { await load() } }.foregroundStyle(ObiInk.link)
            }
        }.ledgerAnimation(value: opened).ledgerAnimation(value: access)
            .ledgerAnimation(value: guide).ledgerAnimation(value: busy).ledgerAnimation(value: failed).disabled(busy)
            .task(id: model.apiClient.map(ObjectIdentifier.init)) {
                access = nil
                token = ""
                await load()
            }
            .onChange(of: phase) { _, next in if next == .active { Task { await load() } } }
            .confirmationDialog(rotate ? "更换令牌？旧令牌将立即失效。" : pending.count > 1 ? "撤销 \(pending.count) 个连接？这些客户端将失去访问权限。"
                                : "撤销连接？该客户端将失去访问权限。",
                                isPresented: $confirm, titleVisibility: .visible) {
                Button(rotate ? "更换令牌" : "撤销连接", role: .destructive) {
                    if rotate, let item = pending.first { change("rotate", name: item.name) }
                    else { change("revoke", connections: pending.map(\.id)) }
                }
            } message: { Text(pending.map(\.name).joined(separator: "、")) }
            .sheet(isPresented: Binding(get: { !token.isEmpty }, set: { if !$0 { token = "" } })) {
                VStack(spacing: 18) {
                    Text("令牌只显示一次").obiType(.body, .semibold)
                    Text(token).obiType(.control).monospaced().privacySensitive().blur(radius: phase == .active ? 0 : 16)
                    Button(copied == "token" ? "已复制" : "复制令牌") {
                        UIPasteboard.general.setItems([["public.utf8-plain-text": token]],
                            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                        copied = "token"
                    }.buttonStyle(ObiActionStyle(primary: true))
                    Button("完成") { token = "" }
                }.padding().ledgerAnimation(value: copied)
            }
    }

    private func instructions(_ url: String) -> some View {
        let text = how == "Claude Code" ? "claude mcp add --transport http obi " + url : url
        let open = guide ?? list.isEmpty   // 没点过时，已有连接就收起
        return VStack(alignment: .leading, spacing: 9) {
            Button { guide = !open } label: {
                HStack {
                    Text("连接方式").bold()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(open ? 180 : 0))
                    Spacer()
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityValue(open ? "已展开" : "已收起")
            if open {
            ObiSegments(values: ["Claude Code", "其他客户端"], selection: $how) { Text($0) }
            HStack {
                Text(text).obiType(.caption).monospaced().contentTransition(.opacity)
                Spacer()
                Button(copied == how ? "已复制" : "复制") { UIPasteboard.general.string = text; copied = how }
                    .foregroundStyle(ObiInk.link).fixedSize()
            }.padding(10).background(ObiInk.track, in: RoundedRectangle(cornerRadius: 10))
            Text("客户端第一次连接会打开 Obi 的审批页，你选好权限后才生效。")
            }
        }.ledgerAnimation(value: how).ledgerAnimation(value: copied)
    }

    private func toggle(_ key: String) { opened = opened == key ? nil : key }
    private func handle(_ item: MCPAccess.Connection, _ action: MCPConnectionRow.Action) {
        switch action {
        case .scopes(let scopes): change("scopes", name: item.name, scopes: scopes, item: item)
        case .rotate: pending = [item]; rotate = true; confirm = true
        case .revoke: ask([item])
        }
    }
    private func ask(_ items: [MCPAccess.Connection]) { pending = items; rotate = false; confirm = true }

    private func load() async {
        guard !model.isLocalSample, !model.isLocal, let session = model.apiClient, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let state = try await model.setting("/api/clients", session: session)
            let next = try JSONDecoder().decode(MCPAccess.self, from: state.encoded())
            access = next
            failed = false
        } catch { if !Task.isCancelled { failed = true } }
    }

    private func change(_ action: String, name: String? = nil, scopes: [String]? = nil, item: MCPAccess.Connection? = nil,
                        connections: [String]? = nil) {
        guard !busy, let session = model.apiClient else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                struct Payload: Encodable {
                    let name, grantId: String?
                    let scopes, previous, connections: [String]?
                }
                let id = item?.grant?.id
                let body = try JSONEncoder().encode(Payload(name: id == nil ? name : nil, grantId: id,
                                                            scopes: scopes, previous: item?.scopes,
                                                            connections: connections))
                let result = try await model.setting("/api/clients/" + action, body: body, session: session)
                access = try JSONDecoder().decode(MCPAccess.self, from: result.encoded())
                copied = ""
                token = result["token"]?.stringValue ?? ""
                opened = nil
                failed = false
            } catch { failed = true }
        }
    }
}
