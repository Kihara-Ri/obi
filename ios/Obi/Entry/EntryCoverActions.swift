// 封面搜索、下载与本地图片，对照 web/src/forms/record/useCoverSearch.ts。
import Foundation
import ObiCore
import ObiEntry
import ObiNetwork
import PhotosUI
import SwiftUI

struct CoverChoice: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let thumbnail: URL?

    init?(_ raw: JSONValue) {
        guard let token = raw["token"]?.stringValue?.whenFilled else { return nil }
        id = token
        title = raw["title"]?.stringValue ?? ""
        subtitle = ["artist", "year", "provider"].compactMap { raw[$0]?.stringValue?.whenFilled }.joined(separator: " · ")
        thumbnail = raw["thumbnail"]?.stringValue.flatMap { URL(string: $0) }
    }

    init(id: String, title: String, subtitle: String, thumbnail: URL? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.thumbnail = thumbnail
    }
}

enum CoverChange {
    case chosen(String, JSONValue?, String)
    case matches([CoverChoice], String)

    static func search(catalog: CatalogService, draft: RecordDraft, showOwnThumbnail: Bool = false) async throws -> Self {
        guard let title = draft.title.whenFilled, let artist = draft.artist.whenFilled else {
            return .matches([], "先填专辑名和艺人")
        }
        let id = draft.releaseInfo["musicBrainzReleaseId"]?.stringValue ?? ""
        let ownURL = showOwnThumbnail ? URL(string: "https://coverartarchive.org/release/\(id)/front-250") : nil
        let own = id.wholeMatch(of: /[0-9a-f-]{36}/) == nil ? [] : [
            CoverChoice(id: "CAAR-" + id, title: "此版本的封面", subtitle: "Cover Art Archive", thumbnail: ownURL),
        ]
        do {
            let response = try await catalog.searchCovers(title: title, artist: artist, releaseID: id)
            let choices = (response["candidates"]?.arrayValues ?? []).compactMap(CoverChoice.init)
            let warnings = !(response["warnings"]?.arrayValues ?? []).isEmpty
            let otherChoices = choices.filter { choice in
                !own.contains { $0.id == choice.id || ($0.thumbnail != nil && $0.thumbnail == choice.thumbnail) }
            }
            let total = own.count + otherChoices.count
            let status = total == 0 ? "没找到封面，可以上传或贴网址" : "找到 \(total) 张，点一张使用"
            return .matches(own + otherChoices, status + (warnings ? " · 部分来源不可用" : ""))
        } catch {
            guard !own.isEmpty, !(error is CancellationError) else { throw error }
            return .matches(own, "此版本的封面已列出；其他来源暂时查不到")
        }
    }

    static func download(catalog: CatalogService, token: String) async throws -> Self {
        let response = try await catalog.downloadCover(token: token)
        guard let cover = response["cover"]?.stringValue?.whenFilled else { throw APIError.invalidResponse }
        return .chosen(cover, response["coverSource"], "已换成所选封面")
    }

    static func upload(_ item: PhotosPickerItem) async throws -> Self {
        guard let bytes = try await item.loadTransferable(type: Data.self), !bytes.isEmpty
        else { throw CoverUploadError.unreadable }
        let jpeg = try await Task.detached { try PhotoEncoder.encode(bytes) }.value
        let cover = "data:image/jpeg;base64," + jpeg.base64EncodedString()
        guard cover.utf8.count <= 2_900_000 else { throw CoverUploadError.tooLarge }
        let source = JSONValue.object([JSONMember("title", .string("")), JSONMember("artist", .string("")),
                                       JSONMember("provider", .string("upload"))])
        return .chosen(cover, source, "已用你上传的封面")
    }
}

private enum CoverUploadError: LocalizedError {
    case unreadable, tooLarge

    var errorDescription: String? {
        switch self {
        case .unreadable: "无法读取图片"
        case .tooLarge: "图片太大，请换一张较小的"
        }
    }
}
