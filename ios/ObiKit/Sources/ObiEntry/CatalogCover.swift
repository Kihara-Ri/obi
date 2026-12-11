// 移植 web/src/forms/record/releaseCover.ts 与 core/version-cover.ts 的封面优先顺序。
import Foundation
import ObiCore

/// 自动匹配封面的结果。
public struct MatchedCover: Equatable, Sendable {
    /// 服务端暂存的封面引用。
    public let cover: String?
    /// 原始封面来源资料。
    public let coverSource: JSONValue?
    /// 与网页一致的匹配提示。
    public let status: String
}

extension CatalogService {
    /// 优先版本正面图，然后候选封面、同专辑封面和数字封面。
    public func matchCover(for candidate: ReleaseCandidate) async -> MatchedCover {
        let own = candidate.id.matches(#"^[0-9a-f-]{36}$"#)
        let fallback = borrow(candidate, own: own)
        if own, let cover = try? await frontCover(id: candidate.id), !cover.isEmpty {
            return .init(cover: cover, coverSource: textFields([
                "title": candidate.title, "artist": candidate.artist, "provider": "Cover Art Archive（此版本）",
            ]), status: "此版本自己的封面")
        }
        if !Task.isCancelled, !candidate.cover.isEmpty,
           let image = await downloadMatch(candidate.cover, status: "此版本自己的封面") {
            return image
        }
        if !Task.isCancelled, let found = await fallback.value, !Task.isCancelled {
            let status = found.text("kind") == "album"
                ? "借用同专辑的封面，包装可能不同" : "借用 iTunes 数字封面，包装可能不同"
            if let image = await downloadMatch(found.text("token"), status: status) { return image }
        }
        return .init(cover: nil, coverSource: nil, status: "没找到封面，可以换一张或上传")
    }

    private func downloadMatch(_ token: String, status: String) async -> MatchedCover? {
        guard !token.isEmpty, let result = try? await downloadCover(token: token),
              let cover = result["cover"]?.stringValue, !cover.isEmpty else { return nil }
        return .init(cover: cover, coverSource: result["coverSource"], status: status)
    }

    private func borrow(_ candidate: ReleaseCandidate, own: Bool) -> Task<JSONValue?, Never> {
        let medium = reportedMedium(candidate.releaseInfo)?.rawValue ?? "auto"
        let key = candidate.id + ":" + medium
        if let task = borrowed[key] { return task }
        var fields = ["title": displayReleaseTitle(candidate.title), "artist": candidate.artist, "medium": medium]
        if own { fields["releaseId"] = candidate.id }
        let body = textFields(fields)
        let task = Task { [weak self] in
            guard let self else { return nil as JSONValue? }
            do {
                let result = try await post("/api/covers/fallback", body)
                return result["candidate"]
            } catch {
                await clearBorrowed(key)
                return nil
            }
        }
        borrowed[key] = task
        return task
    }
    private func clearBorrowed(_ key: String) {
        borrowed[key] = nil
    }
}
