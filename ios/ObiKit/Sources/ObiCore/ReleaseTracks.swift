// 读取已同步的分碟曲目与旧版字符串曲目，对照 web/src/core/tracklist.ts。
import Foundation

public struct ReleaseTrack: Equatable, Sendable {
    public let position: Int
    public let title: String
    public let number: String?
    public let lengthMs: Int?

    public var displayNumber: String {
        number ?? (position < 10 ? "0\(position)" : String(position))
    }

    public var duration: String? {
        guard let lengthMs, lengthMs > 0 else { return nil }
        let seconds = lengthMs / 1000 + (lengthMs % 1000 >= 500 ? 1 : 0)
        let rest = seconds % 60
        return "\(seconds / 60):\(rest < 10 ? "0" : "")\(rest)"
    }
}

public struct ReleaseDisc: Equatable, Sendable {
    public let position: Int
    public let format: String
    public let title: String
    public fileprivate(set) var tracks: [ReleaseTrack]

    public func label(reference: Bool) -> String {
        reference ? "第 \(position) 组" : "\(format) \(position)"
    }
}

public extension ReleaseInfo {
    var trackDiscs: [ReleaseDisc] {
        let structured = (media ?? []).enumerated().compactMap { index, item -> ReleaseDisc? in
            guard let rows = item["tracks"]?.arrayValues, !rows.isEmpty else { return nil }
            let tracks = rows.enumerated().compactMap { offset, row -> ReleaseTrack? in
                guard let title = nonempty(row["title"]?.stringValue) else { return nil }
                return ReleaseTrack(position: row["position"]?.intValue ?? offset + 1, title: title,
                                    number: nonempty(row["number"]?.stringValue), lengthMs: row["lengthMs"]?.intValue)
            }
            return ReleaseDisc(position: item["position"]?.intValue ?? index + 1,
                               format: nonempty(item["format"]?.stringValue) ?? "CD",
                               title: item["title"]?.stringValue ?? "", tracks: tracks)
        }
        if !structured.isEmpty { return structured }
        return legacyDiscs
    }

    private var legacyDiscs: [ReleaseDisc] {
        var discs: [ReleaseDisc] = []
        var lastDisc = 1
        for raw in tracklist ?? [] {
            guard let text = nonempty(raw) else { continue }
            let match = text.wholeMatch(of: /([0-9]{1,2})-([0-9]{1,3})\s+(.+)/)
            let disc = match.flatMap { Int($0.1) } ?? lastDisc
            let title = match.flatMap { nonempty(String($0.3)) } ?? text
            if !discs.contains(where: { $0.position == disc }) {
                discs.append(.init(position: disc, format: "CD", title: "", tracks: []))
            }
            guard let index = discs.firstIndex(where: { $0.position == disc }) else { continue }
            let position = match.flatMap { Int($0.2) } ?? discs[index].tracks.count + 1
            discs[index].tracks.append(.init(position: position, title: title, number: nil, lengthMs: nil))
            lastDisc = disc
        }
        return discs
    }
}

private func nonempty(_ value: String?) -> String? {
    guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
    return text
}
