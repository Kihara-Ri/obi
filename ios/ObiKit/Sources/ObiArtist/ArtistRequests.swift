// 艺人读写请求对照 web/src/core/artists.ts 与 server/routes.py。
import Foundation
import ObiCore
import ObiNetwork

public enum ArtistReadError: LocalizedError, Equatable, Sendable {
    case invalidResponse, identityChanged, incompleteCatalog, offline

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: "服务器响应格式无效"
        case .identityChanged: "当前绑定已被修改，请刷新后重新确认"
        case .incompleteCatalog: "来源目录数量与读取结果不一致，请重新开始刷新"
        case .offline: "网络连接中断，请检查网络后重试"
        }
    }
}

public struct ArtistService: Sendable {
    private let client: APIClient

    public init(client: APIClient) { self.client = client }

    public func profile(name: String, refresh: Bool) async throws -> ArtistProfileResponse {
        let response = try await client.get("/api/artists/profile", query: query(name: name, refresh: refresh))
        try Task.checkCancellation()
        let result = try ArtistProfileResponse(data: response.body)
        guard result.isBound || result.needsResolution else { throw ArtistReadError.invalidResponse }
        return result
    }

    public func catalog(name: String, offset: Int, refresh: Bool, roundID: String?) async throws -> ArtistCatalogPage {
        var items = query(name: name, refresh: refresh)
        items.append(.init(name: "offset", value: String(offset)))
        if let roundID { items.append(.init(name: "roundId", value: roundID)) }
        let response = try await client.get("/api/artists/catalog", query: items)
        try Task.checkCancellation()
        return try ArtistCatalogPage(data: response.body)
    }

    public func resolve(name: String, searchName: String?, force: Bool) async throws -> ArtistResolveResponse {
        var fields: [JSONMember] = [.init("artist", .string(name))]
        if force { fields.append(.init("force", .bool(true))) }
        if let searchName, !searchName.isEmpty { fields.append(.init("searchName", .string(searchName))) }
        return try await post("/api/artists/resolve", fields)
    }

    public func releaseCheck(name: String) async throws -> ArtistReleaseChecks {
        try await post("/api/artists/release-check", [.init("artist", .string(name))])
    }

    private func query(name: String, refresh: Bool) -> [URLQueryItem] {
        var items: [URLQueryItem] = [.init(name: "artist", value: name)]
        if refresh { items.append(.init(name: "refresh", value: "1")) }
        return items
    }

    private func post<T: ArtistResponse>(_ path: String, _ fields: [JSONMember]) async throws -> T {
        let response = try await client.post(path, body: JSONValue.object(fields).encoded())
        try Task.checkCancellation()
        return try T(data: response.body)
    }
}

public enum ArtistWrite: String, CaseIterable, Sendable {
    case bind, link = "work-link", unlink = "work-unlink"

    public var path: String { "/api/artists/" + rawValue }
    public static let identityKey = "artist-identities-v1"
    public static let workLinksKey = "record-work-links-v1"

    public static func bind(name: String, id: String, expected: String?) throws -> Data {
        try JSONValue.object([
            .init("artist", .string(name)), .init("artistMbid", .string(id)),
            .init("expectedArtistMbid", expected.map(JSONValue.string) ?? .null)
        ]).encoded()
    }

    public static func link(name: String, copy: ArtistCopy, workID: String, expected: String?) throws -> Data {
        try JSONValue.object([
            .init("artist", .string(name)), .init("expectedReleaseGroupMbid", expected.map(JSONValue.string) ?? .null),
            .init("recordArtist", .string(copy.record.artist ?? name)), .init("recordId", .string(copy.id)),
            .init("recordTitle", .string(copy.title)), .init("releaseGroupMbid", .string(workID))
        ]).encoded()
    }

    public static func unlink(copyID: String, expected: String) throws -> Data {
        try JSONValue.object([
            .init("expectedReleaseGroupMbid", .string(expected)), .init("recordId", .string(copyID))
        ]).encoded()
    }

    public static func expectedWork(for id: String, snapshot: LedgerSnapshot, checks: ArtistReleaseChecks?) -> String? {
        if let link = checks?.link(for: id), link.state == "confirmed" || link.state == "stale" {
            return link.workID
        }
        // A release match may hide an older manual association in the profile response.
        return snapshot.settings[workLinksKey]?[id]?["releaseGroupMbid"]?.stringValue
    }
}
