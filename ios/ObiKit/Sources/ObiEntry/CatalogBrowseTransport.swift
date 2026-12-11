// 目录浏览复用录入查询的连接、取消和超时，对照 web/src/pages/LookupText.tsx。
import ObiCore

extension CatalogService {
    package func browseCatalog(_ endpoint: String, fields: [String: String], offset: Int? = nil) async throws -> JSONValue {
        var body = textFields(fields)
        if let offset { body = body.with("offset", .number(String(offset))) }
        return try await post("/api/catalog/" + endpoint, body)
    }
}

package func catalogNumberKey(_ value: String) -> String { normalizedCatalog(value) }
