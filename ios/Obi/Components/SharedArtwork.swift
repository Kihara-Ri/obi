// One loader per ledger, including catalog rows, imported reservations and lightboxes.
import Foundation
import ObiCore
import ObiNetwork
import ObiReserve
import SwiftUI

extension EnvironmentValues {
    @Entry var coverLoader: CoverLoader? = nil
}

extension ReserveItem {
    var artworkSource: String? {
        if let cover, !cover.isEmpty { return cover }
        return caaSource
    }
    var caaSource: String? {
        guard source == "musicbrainz", let albumID, UUID(uuidString: albumID) != nil else { return nil }
        return "https://coverartarchive.org/release-group/\(albumID)/front-250"
    }
}

extension CoverLoader {
    func warm() async {
        guard let ledger, let client = ledger.apiClient else { return }
        let doc = ReserveLedger(ledger.snapshot)
        let wanted = (doc.mine + doc.people.flatMap(\.items)).compactMap(\.artworkSource)
        let stock = ledger.snapshot.records.compactMap { Record($0).cover }
        var seen = Set<String>()
        let keys = (wanted + stock).filter { !$0.isEmpty && seen.insert($0).inserted }
        await disk.pin(keys)
        try? await Task.sleep(for: .milliseconds(600))
        for key in keys {
            guard !Task.isCancelled, ledger.apiClient === client else { break }
            if await disk.needsFetch(key) { _ = try? await bytes(key, client: client) }
        }
    }

    func bytes(_ key: String, client: APIClient) async throws -> Data? {
        let path: String
        let query: [URLQueryItem]
        if ArtworkReference.cover(key).request != nil ||
            key.wholeMatch(of: #/\/api\/artists\/artwork\/[a-fA-F0-9-]{36}/#) != nil {
            path = key
            query = []
        } else if let remote = URL(string: key), remote.scheme == "https", remote.host != nil {
            path = "/api/covers/artwork"
            query = [.init(name: "url", value: key)]
        } else { return nil }
        return try await disk.bytes(key) {
            let reply = try await client.get(path, query: query)
            guard reply.header("Content-Type")?.hasPrefix("image/") == true else { throw APIError.invalidResponse }
            return reply.body
        }
    }
}

struct CachedArtwork: View {
    let source: String
    let fallback: String?
    let side: CGFloat
    @Environment(\.coverLoader) private var loader
    var body: some View {
        ArtworkView(source: nil, label: "封面", loader: loader, lastSynced: nil, side: side,
                    catalogSources: [source, fallback].compactMap { $0 }.filter { !$0.isEmpty })
            .accessibilityHidden(true)
    }
}
