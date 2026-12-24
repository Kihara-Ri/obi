// 实物照片存相册与分享的状态：取原图 → 写入相册 → 短暂显示完成，对照 web/src/components/ui/photoSave.ts。
// 进行中不接受第二次点按，免得同一张存两份。
import Foundation
import ObiNetwork
import ObiSync
import Observation

@MainActor @Observable
final class PhotoSaver {
    enum Phase: Equatable {
        case idle, working, done(Int)

        var notice: String? {
            guard case .done(let count) = self else { return nil }
            return count == 1 ? "已保存到相册" : "已保存 \(count) 张到相册"
        }
    }

    struct Sharing: Identifiable {
        let id = UUID()
        let files: [URL]
    }

    private(set) var phase = Phase.idle
    var denied = false
    var error: String?
    var sharing: Sharing?
    let photos = OriginalPhotos()

    @ObservationIgnored private let write: ([URL]) async throws -> Void
    @ObservationIgnored private var reset: Task<Void, Never>?

    init(write: @escaping ([URL]) async throws -> Void = PhotoLibrary.save) { self.write = write }

    func save(_ originals: [ArtworkReference], model: LedgerModel) {
        Task { await save { try await self.fetch(originals, model: model) } }
    }

    func save(files: () async throws -> [URL]) async {
        await run {
            let files = try await files()
            try await write(files)
            return .done(files.count)
        }
        guard phase != .idle else { return }
        reset = Task {
            try? await Task.sleep(for: .milliseconds(2200))
            if !Task.isCancelled { phase = .idle }
        }
    }

    func share(_ originals: [ArtworkReference], model: LedgerModel) {
        Task {
            await run {
                sharing = Sharing(files: try await fetch(originals, model: model))
                return .idle
            }
        }
    }

    private func run(_ work: () async throws -> Phase) async {
        guard phase != .working else { return }
        reset?.cancel()
        phase = .working
        do { phase = try await work() } catch {
            phase = .idle
            if case PhotoLibrary.Failure.denied = error { denied = true } else { self.error = error.localizedDescription }
        }
    }

    private func fetch(_ originals: [ArtworkReference], model: LedgerModel) async throws -> [URL] {
        guard let client = model.apiClient else { throw APIError.requiresLogin }
        var files: [URL] = []
        for original in originals {
            files.append(try await photos.fetch(original, using: client))
            guard client === model.apiClient else { throw APIError.requiresLogin }
        }
        return files
    }
}
