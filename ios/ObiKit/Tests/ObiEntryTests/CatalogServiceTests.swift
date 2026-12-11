// 核对 server/routes.py 的网络契约和网页封面回退顺序。
import Foundation
import ObiCore
@testable import ObiEntry
import ObiNetwork
import Synchronization
import Testing

private let physicalID = "eface000-0000-4000-8000-000000000001"

@Test func detachedEntryCatalogKeepsItsTransportUntilRequestFinishes() async throws {
    let catalog = try EntryHTTPStub { _ in .init(200, #"{"candidates":[]}"#) }.catalog
    let lookup = try await catalog.catalogNumber("EX-101")
    #expect(lookup.candidates.isEmpty)
}

@Test func catalogReadsCurrentClientForEachRequest() async throws {
    let first = try EntryHTTPStub { _ in .init(200, #"{"releaseInfo":{"format":"CD"}}"#) }
    let second = try EntryHTTPStub { _ in .init(200, #"{"releaseInfo":{"format":"Vinyl"}}"#) }
    let current = Mutex<EntryHTTPStub?>(nil)
    let catalog = CatalogService(clientProvider: { current.withLock { $0?.api } })

    await #expect(throws: APIError.requiresLogin) { try await catalog.releaseDetails(id: physicalID) }
    current.withLock { $0 = first }
    #expect(try await catalog.releaseDetails(id: physicalID).text("format") == "CD")
    current.withLock { $0 = second }
    #expect(try await catalog.releaseDetails(id: physicalID).text("format") == "Vinyl")
    current.withLock { $0 = nil }
    await #expect(throws: APIError.requiresLogin) { try await catalog.barcode("4006381333931") }
    #expect(first.requests().count == 1 && second.requests().count == 1)
}

@Test(arguments: [URLError.Code.cannotConnectToHost, .timedOut])
func catalogTransportErrorsAreUnavailable(_ code: URLError.Code) async throws {
    let stub = try EntryHTTPStub { _ in throw URLError(code) }
    let catalog = CatalogService(clientProvider: { stub.api })
    do {
        _ = try await catalog.catalogNumber("SAMPLE-1")
        Issue.record("预期资料库请求通信失败")
    } catch {
        let outcome = Outcome.unavailable(note: code == .timedOut ? "查询超时" : "")
        #expect(failureOf(error) == outcome)
        #expect(error as? APIError != .requiresLogin)
    }
}

@Test func catalogRetriesLateUnauthorizedResponseOnReplacementClient() async throws {
    let replacement = try EntryHTTPStub { _ in .init(200, #"{"releaseInfo":{"format":"CD"}}"#) }
    let current = Mutex<EntryHTTPStub?>(nil)
    let old = try EntryHTTPStub { _ in
        current.withLock { $0 = replacement }
        return .init(401)
    }
    current.withLock { $0 = old }
    let service = CatalogService(clientProvider: { current.withLock { $0?.api } })
    #expect(try await service.releaseDetails(id: physicalID).text("format") == "CD")
    #expect(old.requests().count == 1 && replacement.requests().count == 1)
}

@Test func catalogUsesExactPathsFieldsAndStashFlags() async throws {
    let stub = try EntryHTTPStub { request in
        switch request.path {
        case "/api/catalog/barcode", "/api/catalog/number":
            return .init(200, #"{"candidates":[{"id":"discogs-1","title":"示例","releaseInfo":{"extra":{"x":1}},"ranking":42}],"sources":{"discogs":"found","musicbrainz":"none"}}"#)
        case "/api/release-details": return .init(200, #"{"releaseInfo":{"format":"CD","extra":true}}"#)
        case "/api/catalog/barcode/verify": return .init(200, #"{"valid":true,"barcodeConfirmedByUser":"1"}"#)
        case "/api/catalog/front-cover": return .init(200, #"{"cover":"/api/cover/example.jpg"}"#)
        case "/api/covers/download": return .init(200, #"{"cover":"/api/cover/sample.jpg","coverSource":{"future":42}}"#)
        default: return .init(404)
        }
    }
    let barcode = try await stub.catalog.barcode("4006381333931", medium: .cd)
    let number = try await stub.catalog.catalogNumber("EX+10", medium: .vinyl)
    #expect(barcode == number)
    #expect(barcode.candidates.first?.json["ranking"]?.intValue == 42)
    #expect(barcode.candidates.first?.releaseInfo["extra"]?["x"]?.intValue == 1)
    #expect(barcode.sources.objectMembers?.map(\.key) == ["discogs","musicbrainz"])
    #expect(try await stub.catalog.releaseDetails(id: "EX+10", medium: .other)["extra"] == .bool(true))
    #expect(try await stub.catalog.verifyBarcode("4006381333931", releaseID: "ndl-1").text("barcodeConfirmedByUser") == "1")
    #expect(try await stub.catalog.frontCover(id: physicalID) == "/api/cover/example.jpg")
    #expect(try await stub.catalog.downloadCover(token: "example-token")["coverSource"]?["future"]?.intValue == 42)

    let requests = stub.requests()
    #expect(requests.map(\.method) == ["POST", "POST", "GET", "POST", "GET", "POST"])
    #expect(requests.allSatisfy { $0.authorization == "Bearer entry-test-token" })
    #expect(requests[0].body == textFields(["barcode": "4006381333931", "medium": "cd"]))
    #expect(requests[1].body == textFields(["catalogNumber": "EX+10", "medium": "vinyl"]))
    #expect(requests[2].url.query == "id=EX%2B10&medium=other")
    #expect(requests[3].body == textFields(["barcode": "4006381333931", "releaseId": "ndl-1"]))
    #expect(requests[4].url.query == "stash=1&id=" + physicalID)
    #expect(requests[5].body == textFields(["token": "example-token"]).with("stash", .bool(true)))
}

@Test(arguments: ["own", "candidate", "album", "digital", "missing"])
func matchCoverTriesTheNextEligibleSource(_ expected: String) async throws {
    let stub = try EntryHTTPStub { request in
        switch request.path {
        case "/api/catalog/front-cover":
            return expected == "own" ? .init(200, #"{"cover":"/api/cover/own.jpg"}"#) : .init(404)
        case "/api/covers/fallback":
            switch expected {
            case "album": return .init(200, #"{"candidate":{"token":"borrowed","kind":"album"}}"#)
            case "digital": return .init(200, #"{"candidate":{"token":"borrowed","kind":"digital"}}"#)
            default: return .init(503)
            }
        case "/api/covers/download":
            let token = request.body?.text("token")
            if token == "borrowed" || expected == "candidate" {
                return .init(200, #"{"cover":"/api/cover/test.jpg","coverSource":{"title":"示例"}}"#)
            }
            return .init(503)
        default: return .init(404)
        }
    }
    let candidate = ReleaseCandidate(makeCandidate(physicalID, "GB", "2010", ["format":"LP"]).json
        .withText("title", "[示例]").withText("cover", "direct"))
    let image = await stub.catalog.matchCover(for: candidate)
    let expectedText = ["own": "此版本自己的封面", "candidate": "此版本自己的封面",
                        "album": "借用同专辑的封面，包装可能不同", "digital": "借用 iTunes 数字封面，包装可能不同",
                        "missing": "没找到封面，可以换一张或上传"]
    #expect(image.status == expectedText[expected])
    #expect((image.cover == nil) == (expected == "missing"))
    let downloads = stub.requests("/api/covers/download").map { $0.body?.text("token") }
    switch expected {
    case "own":
        #expect(downloads.isEmpty)
        #expect(image.coverSource?.text("provider") == "Cover Art Archive（此版本）")
    case "album", "digital":
        #expect(downloads == ["direct", "borrowed"])
        let fallback = try #require(stub.requests("/api/covers/fallback").first?.body)
        #expect(fallback.text("title") == "示例" && fallback.text("artist") == "示例艺人")
        #expect(fallback.text("medium") == "vinyl" && fallback.text("releaseId") == physicalID)
        _ = await stub.catalog.matchCover(for: candidate)
        #expect(stub.requests("/api/covers/fallback").count == 1)
    default: #expect(downloads == ["direct"])
    }
}

@Test func deadlineAndHTTPFailuresMapToWebOutcomes() async throws {
    let stub = try EntryHTTPStub(timeout: .milliseconds(50)) { request in
        switch request.path {
        case "/api/catalog/barcode":
            return .init(200, #"{"candidates":[]}"#, delay: 0.18)
        case "/api/catalog/number":
            if request.body?.text("catalogNumber") == "down" {
                return .init(400, #"{"error":"发行资料库暂时不可用，请稍后重试"}"#)
            }
            return .init(400, #"{"error":"唱片编号包含不支持的字符"}"#)
        default: return .init(503)
        }
    }
    await #expect(throws: APIError.timedOut) { _ = try await stub.catalog.barcode("4006381333931") }
    #expect(failureOf(APIError.timedOut) == .unavailable(note: "查询超时"))
    #expect(failureOf(URLError(.networkConnectionLost)) == .unavailable(note: ""))
    // 用常规时限验证服务端错误，避免把测试机调度延迟算作查询超时。
    let errors = try EntryHTTPStub { request in
        request.body?.text("catalogNumber") == "down"
            ? .init(400, #"{"error":"发行资料库暂时不可用，请稍后重试"}"#)
            : .init(400, #"{"error":"唱片编号包含不支持的字符"}"#)
    }
    for (number, outcome) in [("down", Outcome.unavailable(note: "")),
                              ("nope", .invalid(message: "唱片编号包含不支持的字符"))] {
        do {
            _ = try await errors.catalog.catalogNumber(number)
            Issue.record("应当返回服务端校验错误")
        } catch {
            #expect(failureOf(error) == outcome)
        }
    }
}
