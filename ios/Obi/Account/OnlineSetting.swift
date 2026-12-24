// 设置只对当前登录会话直连，敏感字段不经过写操作队列或离线副本。
import ObiCore
import ObiNetwork
import ObiSync
import SwiftUI

extension LedgerModel {
    func setting(_ path: String, body: Data? = nil, session: APIClient?) async throws -> JSONValue {
        guard let session, session === apiClient, !isLocalSample, !isLocal else { throw APIError.requiresLogin }
        let response: APIResponse
        if let body { response = try await session.post(path, body: body) }
        else { response = try await session.get(path) }
        guard session === apiClient, !Task.isCancelled else { throw CancellationError() }
        return try JSONValue(data: response.body)
    }
}

struct OnlineSetting: View {
    let model: LedgerModel
    let engine: Bool
    @State private var state: JSONValue?
    @State private var busy = false
    @State private var failed = false
    @State private var confirm = false
    @State private var token = ""
    private var active: Bool { state?[engine ? "installed" : "enabled"]?.boolValue == true }
    private var path: String { engine ? "/api/plugins/album-engine" : "/api/settings/discogs" }
    private var online: Bool { !model.isLocalSample && !model.isLocal && model.apiClient != nil }
    private var row: AdvancedRow {
        let pill = state == nil ? (online ? "—" : "离线") : (engine ? (active ? "已安装" : "未安装") : (active ? "开启" : "未开启"))
        if engine {
            let sub = active ? "3D 数字实体 · " + (state?["version"]?.stringValue ?? "") : "3D 数字实体插件"
            return AdvancedRow("Album Engine", "cube", sub, ObiInk.green, pill)
        }
        let name = state?["username"]?.stringValue.map { " · " + $0 } ?? ""
        let hint = "令牌 …" + (state?["hint"]?.stringValue ?? "") + name
        return AdvancedRow("Discogs", .web(.discogs), active ? hint : "填访问令牌后开启 · 条码与编号", ObiInk.link, pill)
    }

    var body: some View {
        AdvancedDisclosure(row: row, onClose: { token = "" }) {
            if !online { Text("连接服务器后可查看和管理。") }
            else if state != nil {
                if engine { plugin } else { discogs }
            }
            if busy { ProgressView() }
            if failed {
                Text(state == nil ? "暂时无法读取状态。" : "操作未确认，请刷新状态后再试。").foregroundStyle(ObiInk.red)
                Button("刷新状态") { Task { await request() } }.foregroundStyle(ObiInk.link)
            }
        }.disabled(busy).ledgerAnimation(value: state).ledgerAnimation(value: busy).ledgerAnimation(value: failed)
            .task(id: model.apiClient.map(ObjectIdentifier.init)) {
                state = nil
                token = ""
                if online { await request() }
            }
            .confirmationDialog(engine ? (active ? "卸载 Album Engine？" : "安装 Album Engine？") : "移除 Discogs 令牌？",
                                isPresented: $confirm, titleVisibility: .visible) {
                Button(engine ? (active ? "卸载" : "安装") : "移除", role: active ? .destructive : nil) {
                    Task { await request(write: true, remove: true) }
                }
            }
    }

    @ViewBuilder private var plugin: some View {
        Text("安装后可使用 3D 数字实体。卸载会保留实体资料与素材。")
        if let version = state?["availableVersion"]?.stringValue { Text("可安装版本 " + version) }
        let running = state?["busy"]?.boolValue == true
        if running { Text("数字实体任务正在运行，结束后可卸载。") }
        if let error = state?["error"]?.stringValue, !error.isEmpty { Text(error).foregroundStyle(ObiInk.red) }
        Button(active ? "卸载 Album Engine" : "安装 Album Engine") { confirm = true }
            .buttonStyle(ObiActionStyle(primary: !active))
            .disabled(running || (!active && state?["available"]?.boolValue != true) || state?["revision"]?.intValue == nil)
        Button("刷新状态") { Task { await request() } }.foregroundStyle(ObiInk.link)
    }

    @ViewBuilder private var discogs: some View {
        if state?["from"]?.stringValue == "env" { Text("令牌来自服务器环境变量。") }
        if active { Text("已开启。条码和唱片编号查询会一起查 Discogs。") }
        if state?["editable"]?.boolValue == true {
            SecureField("粘贴 Discogs 令牌", text: $token).textInputAutocapitalization(.never)
                .autocorrectionDisabled().padding(12).background(ObiInk.track, in: RoundedRectangle(cornerRadius: 10))
                .onDisappear { token = "" }
            Button(active ? "核对并更换" : "核对并开启") { Task { await request(write: true) } }
                .buttonStyle(ObiActionStyle(primary: true)).disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if active && state?["from"]?.stringValue == "settings" {
                Button("移除令牌") { confirm = true }.foregroundStyle(ObiInk.red)
            }
            Link("Discogs Settings → Developers ↗", destination: URL(string: "https://www.discogs.com/settings/developers")!)
                .foregroundStyle(ObiInk.link)
            Text("点 Generate new token，复制过来。令牌存在服务器上，不进备份。")
        }
    }

    private func request(write: Bool = false, remove: Bool = false) async {
        guard !busy else { return }
        let session = model.apiClient
        busy = true
        failed = false
        defer { busy = false }
        do {
            if write && engine {
                guard let revision = state?["revision"]?.intValue else { return }
                let payload = try JSONEncoder().encode(["expectedRevision": revision])
                _ = try await model.setting(path + (active ? "/uninstall" : "/install"), body: payload, session: session)
            }
            var body: Data?
            if write && !engine {
                let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
                guard remove || !value.isEmpty else { return }
                body = try JSONEncoder().encode(["token": remove ? "" : value])
                token = ""
            }
            state = try await model.setting(path, body: body, session: session)
        } catch { if !Task.isCancelled { failed = true } }
    }
}
