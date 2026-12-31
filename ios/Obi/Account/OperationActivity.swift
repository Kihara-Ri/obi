// 连接与全部活动按需读取，审批只发给当前在线会话。
import ObiCore
import ObiNetwork
import ObiSync
import SwiftUI

struct OperationActivity: View {
    let model: LedgerModel
    var connection: String = ""
    struct Event: Decodable, Identifiable, Equatable {
        let id, title, source, actor, outcome, operation, detail: String
        let at: Double
        let ms: Int
    }
    struct Review: Decodable, Identifiable, Equatable {
        let id, actor, title, summary: String
        let expiresAt: Double
    }
    struct Page: Decodable, Equatable {
        var items: [Event]
        var pending: [Review]
        let next: String?
        let incomplete: Bool
    }
    @State private var open = false
    @State private var selected: String?
    @State private var page: Page?
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(open ? "收起活动" : connection.isEmpty ? "全部活动" : "活动记录") {
                ObiHaptics.tick()
                open.toggle()
                if open { Task { await load() } }
            }.foregroundStyle(ObiInk.link)
            if open {
                HStack {
                    Text(busy ? "读取中…" : status).obiType(.caption)
                    Spacer()
                    Button("刷新") { Task { await load() } }.disabled(busy)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(page?.pending ?? []) { item in
                            row(item.id, item.title, item.actor + " · " + time(item.expiresAt) + " 前有效", "待确认")
                            if selected == item.id {
                                Text(item.summary).obiType(.caption).privacySensitive()
                                HStack {
                                    Button("拒绝") { Task { await load(item: item, decision: "deny") } }
                                    Spacer()
                                    Button("允许本次提交") { Task { await load(item: item, decision: "allow") } }
                                }.foregroundStyle(ObiInk.link).disabled(busy)
                            }
                        }
                        ForEach(page?.items ?? []) { item in
                            row(item.id, item.title, item.source + " · " + item.actor + " · " + time(item.at), item.outcome)
                            if selected == item.id {
                                Text("\(item.operation) · \(item.ms) ms\n\(item.detail)").obiType(.caption).textSelection(.enabled)
                            }
                        }
                        if let next = page?.next {
                            Button("查看更多") { Task { await load(before: next) } }.disabled(busy)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 330)
            }
        }.ledgerAnimation(value: open).ledgerAnimation(value: selected).ledgerAnimation(value: page)
            .ledgerAnimation(value: busy).ledgerAnimation(value: message)
            .onChange(of: model.apiClient.map(ObjectIdentifier.init)) { _, _ in
                page = nil
                open = false
                message = ""
            }
    }

    private var status: String {
        if !message.isEmpty { return message }
        if page?.incomplete == true { return "记录可能不完整" }
        return page?.items.isEmpty == true && page?.pending.isEmpty == true ? "暂无活动" : "最近活动"
    }

    private func time(_ at: Double) -> String {
        LedgerDate.moment(Date(timeIntervalSince1970: at))
    }

    private func row(_ id: String, _ title: String, _ subtitle: String, _ outcome: String) -> some View {
        Button { selected = selected == id ? nil : id } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).obiType(.control)
                    Text(subtitle).obiType(.caption).foregroundStyle(ObiInk.muted)
                }
                Spacer()
                Text(outcome).obiType(.caption).foregroundStyle(ObiInk.link)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func load(before: String = "", item: Review? = nil, decision: String = "") async {
        guard !busy, let session = model.apiClient else { return }
        busy = true
        message = ""
        defer { busy = false }
        do {
            if let item {
                let body = try JSONEncoder().encode(["id": item.id, "decision": decision])
                _ = try await model.setting("/api/clients/review", body: body, session: session)
            }
            let query = [URLQueryItem(name: "connection", value: connection), URLQueryItem(name: "before", value: before)]
            let response = try await session.get("/api/clients/activity", query: query)
            guard session === model.apiClient, !Task.isCancelled else { return }
            var next = try JSONDecoder().decode(Page.self, from: response.body)
            if !before.isEmpty, let page {
                next.items = page.items + next.items
                next.pending = page.pending
            } else { selected = nil }
            page = next
            if item != nil { message = decision == "allow" ? "已允许，等待原连接提交" : "已拒绝" }
        } catch {
            message = item == nil ? "暂时无法读取，请刷新" : "审批结果未确认，请刷新核对"
        }
    }
}
