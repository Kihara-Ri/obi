// 艺人页在线读取、搜索与副本核对状态，对照 web/src/forms/ArtistDrawer.tsx 与 hooks/useReleaseCheck.ts。
import Foundation
import Observation
import ObiNetwork

@MainActor @Observable
public final class ArtistLibrary {
    public let name: String
    public private(set) var profile: ArtistProfileResponse?
    public private(set) var profileLoading = true
    public private(set) var profileError: String?
    public private(set) var refreshingProfile = false
    public private(set) var resolution: ArtistResolveResponse?
    public private(set) var expectedIdentity: String?
    public private(set) var searchBusy = false
    public private(set) var searchError: String?
    public private(set) var catalogSource: ArtistSourceInfo?
    public private(set) var works: [ArtistWork] = []
    public private(set) var complete = false
    public private(set) var progress: ArtistCatalogProgress?
    public private(set) var catalogError: String?
    public internal(set) var verification: ArtistReleaseChecks?
    public internal(set) var checkRound = 0
    public internal(set) var checkStatus = CheckStatus.idle
    @ObservationIgnored var runningCheck: UUID?

    public init(name: String) { self.name = name }

    public func load(_ service: ArtistService?, refresh: Bool, resolveIfNeeded: Bool = true) async {
        profileLoading = true
        checkRound += 1
        checkStatus = .idle
        refreshingProfile = refresh
        profileError = nil
        progress = nil
        do {
            guard let service else { throw ArtistReadError.offline }
            let response = try await service.profile(name: name, refresh: refresh)
            if response.identityID != profile?.identityID {
                works = []
                complete = false
                catalogSource = nil
                clearResolution()
            }
            profile = response
            profileLoading = false
            verification = response.verification
            checkRound += 1
            if response.needsResolution {
                if resolveIfNeeded, resolution == nil, !searchBusy, await search(service, term: nil, force: false) {
                    await load(service, refresh: true, resolveIfNeeded: false)
                }
            } else if let id = response.identityID {
                await loadCatalog(service, identity: id, refresh: refresh)
            }
        } catch {
            guard !Task.isCancelled else { return }
            profileLoading = false
            profileError = Self.readMessage(error)
        }
    }

    public func search(_ service: ArtistService?, term: String?, force: Bool) async -> Bool {
        guard !searchBusy else { return false }
        searchBusy = true
        searchError = nil
        resolution = nil
        expectedIdentity = profile?.identityID
        defer { searchBusy = false }
        do {
            guard let service else { throw ArtistReadError.offline }
            let result = try await service.resolve(name: name, searchName: term, force: force)
            if result.status == "resolved" { return true }
            resolution = result
            return false
        } catch {
            guard !Task.isCancelled else { return false }
            searchError = Self.readMessage(error)
            return false
        }
    }

    public func clearResolution() {
        resolution = nil
        searchError = nil
    }

    private func loadCatalog(_ service: ArtistService, identity: String, refresh: Bool) async {
        catalogError = nil
        let keepOld = complete
        var round = ArtistCatalogRound()
        var restarted = false
        progress = ArtistCatalogProgress(loaded: 0, total: nil, refreshing: refresh)
        while !Task.isCancelled {
            do {
                let page = try await service.catalog(name: name, offset: round.offset, refresh: refresh, roundID: round.id)
                guard profile?.identityID == identity else { return }
                catalogSource = page.source
                let next = try round.accept(page, identity: identity)
                if page.complete {
                    works = round.works
                    complete = true
                    progress = nil
                    return
                }
                if !keepOld { works = round.works }
                round.offset = next ?? 0
                progress = ArtistCatalogProgress(loaded: round.loaded, total: page.total, refreshing: refresh)
            } catch APIError.conflict where !restarted && !Task.isCancelled {
                restarted = true
                round = ArtistCatalogRound()
                progress = ArtistCatalogProgress(loaded: 0, total: nil, refreshing: refresh)
            } catch {
                guard !Task.isCancelled else { return }
                catalogError = Self.readMessage(error)
                progress = nil
                return
            }
        }
    }

    private static func readMessage(_ error: any Error) -> String {
        if case APIError.networkUnavailable = error { return ArtistReadError.offline.localizedDescription }
        return error.localizedDescription
    }

}
