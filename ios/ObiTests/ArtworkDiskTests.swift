// Persistent artwork reuse across loaders, variant boundaries, cancellation and account cleanup.
import Foundation
import Testing
@testable import Obi

private actor FixturePictures {
    var requests = 0
    let bytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+sFncAAAAASUVORK5CYII=")!
    func load() async throws -> Data {
        requests += 1
        try await Task.sleep(for: .milliseconds(30))
        return bytes
    }
}

@Test func artworkSurvivesRestartAndSeparatesEditions() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let images = FixturePictures()
    let group = "https://coverartarchive.org/release-group/00000000-0000-0000-0000-000000000001/front-"
    let cache = ArtworkDisk(account: "test", root: root)
    async let first = cache.bytes(group + "500") { try await images.load() }
    async let second = cache.bytes(group + "500") { try await images.load() }
    let pair = try await (first, second)
    #expect(pair.0 != nil && pair.0 == pair.1)
    #expect(await images.requests == 1)
    let next = ArtworkDisk(account: "test", root: root)
    let small = try await next.bytes(group + "250") { try await images.load() }
    #expect(small == pair.0)
    #expect(await images.requests == 1)
    _ = try await next.bytes(group.replacing("release-group", with: "release") + "250") { try await images.load() }
    #expect(await images.requests == 2)
    _ = try await ArtworkDisk(account: "other", root: root).bytes(group + "500") { try await images.load() }
    #expect(await images.requests == 3)
    await next.clear()
    _ = try await ArtworkDisk(account: "test", root: root).bytes(group + "500") { try await images.load() }
    #expect(await images.requests == 4)
}

@Test func pinnedArtworkSurvivesEviction() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let images = FixturePictures()
    let disk = ArtworkDisk(account: "test", root: root, limit: 1)
    await disk.pin(["keep"])
    for name in ["keep","browse","keep","browse"] {
        _ = try await disk.bytes(name) { try await images.load() }
    }
    #expect(await images.requests == 3)
}
