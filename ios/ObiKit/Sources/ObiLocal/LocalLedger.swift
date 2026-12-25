// 本机账本：没有服务器时回答 App 的 /api 请求，并把操作记下来供连接后合并（D-074）。
import Foundation
import ObiCore
import ObiNetwork

/// 存在手机上的完整账本。写入规则与服务器一致，所有访问在这个 actor 内串行。
public actor LocalLedger: LocalResponder {
    /// 本机账本用于请求的占位来源。
    public static let origin = URL(string: "obi-local://ledger")!

    let store: LocalStore
    private let fetch: RateFetch
    private let session = UUID().uuidString
    private var version = 0
    private var cached: (tag: String, state: LocalState)?

    /// 打开数据目录里的账本，没有时新建。
    public init(directory: URL) throws { try self.init(directory: directory, clock: LocalClock(), fetch: LocalRates.fetch) }

    init(directory: URL, clock: LocalClock, fetch: @escaping RateFetch) throws {
        store = try LocalStore(directory: directory, clock: clock)
        self.fetch = fetch
    }

    /// 回答一次请求。规则拒绝时返回对应状态码，不抛错。
    public func respond(to request: URLRequest) async throws -> APIResponse {
        guard let url = request.url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw APIError.invalidAPIPath }
        let query = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 }
        do {
            if request.httpMethod == "POST" {
                return try await post(parts.path, body: request.httpBody ?? Data(), key: request.value(forHTTPHeaderField: "Idempotency-Key"),
                                      at: request.value(forHTTPHeaderField: "Operation-Time").flatMap { Int($0) })
            }
            return try await get(parts.path, query: query, etag: request.value(forHTTPHeaderField: "If-None-Match"))
        } catch let error as LocalRuleError {
            return .json(.object([.init("error", .string(error.message))]), status: error.status)
        }
    }

    private func get(_ path: String, query: [String: String], etag: String?) async throws -> APIResponse {
        switch path {
        case "/api/sync/changes":
            try store.transaction { try store.settleShipments() }
            let tag = tag
            if etag == tag { return APIResponse(status: 304, body: Data(), headers: ["etag": tag]) }
            return .json(try state().changes(cursor: "local:\(session):\(version)", version: version), headers: ["etag": tag])
        case "/api/album-favorites": return .json(try write { try store.favorites() })
        case "/api/rate":
            let day = query["date"] ?? ""
            await warm([day])
            var reply: LocalRow = ["date": .string(day)]
            reply.merge(try store.quote(day))
            return .json(reply.json)
        case "/api/export":
            let sales = query["scope"] == "sales", state = try state()
            let name = (sales ? "sales-" : "albums-") + store.clock.today.replacingOccurrences(of: "-", with: "") + ".csv"
            return APIResponse(status: 200, body: sales ? LocalCSV.sales(state) : LocalCSV.albums(state),
                               headers: ["content-type": "text/csv; charset=utf-8", "content-disposition": "attachment; filename=\"\(name)\""])
        default: return try image(path)
        }
    }

    private func image(_ path: String) throws -> APIResponse {
        let parts = path.split(separator: "/").map(String.init)
        var found: (name: String, data: Data)?
        if parts.count == 3, parts[1] == "cover" { found = store.files.cover(parts[2]).map { (parts[2], $0) } }
        else if parts.count == 4, parts[1] == "photo", let index = Int(parts[3]) {
            let names = try store.photoNames(parts[2])
            if names.indices.contains(index) { found = store.files.photo(names[index]).map { (names[index], $0) } }
        } else { throw Self.needsServer }
        guard let found else { throw LocalRuleError(status: 404, message: "图片不在这台手机上") }
        return APIResponse(status: 200, body: found.data, headers: ["content-type": LocalFiles.type(of: found.name)])
    }

    static let needsServer = LocalRuleError(status: 403, message: "这项功能需要连接服务器")

    private func post(_ path: String, body: Data, key: String?, at: Int?) async throws -> APIResponse {
        guard let row = LocalRow(try? JSONValue(data: body)) else { throw LocalRuleError.invalid("请求内容格式不正确") }
        if path == "/api/rates/prepare" { return try await prepareRates(row) }
        guard let command = LocalStore.commands[path] else { throw Self.needsServer }
        await warm(try store.rateDays(path: path, body: row))
        let reply = try write { () -> Data in
            guard let key else { return try store.transaction { try command(store, row).encoded() } }
            return try store.write(key: key, path: path, body: body, at: at) { try command(store, row) }
        }
        return APIResponse(status: 200, body: reply, headers: ["content-type": "application/json"])
    }

    // MARK: 派生状态

    private var tag: String { "\"\(session)-\(version)-\(store.rates.generation)-\(store.clock.today)-\(store.changes)\"" }

    func write<Value>(_ change: () throws -> Value) throws -> Value {
        version += 1
        return try change()
    }

    func state() throws -> LocalState {
        let tag = tag
        if let cached, cached.tag == tag { return cached.state }
        let state = try store.state()
        cached = (tag, state)
        return state
    }

    // MARK: 汇率

    private func prepareRates(_ body: LocalRow) async throws -> APIResponse {
        guard let items = body["dates"]?.arrayValues, items.count <= 500 else { throw LocalRuleError.invalid("汇率日期列表无效") }
        let days = items.compactMap(\.stringValue)
        try ensure(days.count == items.count, "汇率日期列表无效")
        await warm(days, limit: 1)
        return .json(.object([.init("quotes", .array(try days.map { try store.quote($0).json })),
                              .init("status", store.rateStatus(needed: try store.neededDates(days)))]))
    }

    /// 取缺少的汇率。没网时记下稍后再试，不影响其他操作。
    private func warm(_ days: [String], limit: Int = .max) async {
        guard let needed = try? store.neededDates(days) else { return }
        for window in LocalRates.windows(needed).prefix(limit) {
            do {
                let found = try await fetch(window.start, min(window.end, store.clock.today))
                try store.record(found, window: window)
            } catch {
                try? store.record(nil, window: window, error: String(error.localizedDescription.prefix(100)))
                return
            }
        }
    }
}

extension APIResponse {
    static func json(_ value: JSONValue, status: Int = 200, headers: [String: String] = [:]) -> APIResponse {
        let body = (try? value.encoded()) ?? Data()
        return APIResponse(status: status, body: body, headers: headers.merging(["content-type": "application/json"]) { $1 })
    }
}
