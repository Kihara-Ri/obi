// 移植 web/src/core/release-flow.ts 的结果、错误和来源提示归类。
import Foundation
import ObiCore
import ObiNetwork

/// 出错的来源与原因，维持服务端提供的来源顺序。
public func failedSources(_ sources: JSONValue = .object([])) -> String {
    failures(sources).map { name, reason in reason.hasPrefix(name) ? reason : "\(name)：\(reason)" }
        .joined(separator: "；")
}

/// 出错的来源名，供有部分结果时使用。
public func failedNames(_ sources: JSONValue = .object([])) -> String {
    failures(sources).map(\.name).joined(separator: "、")
}

private func failures(_ sources: JSONValue) -> [(name: String, reason: String)] {
    (sources.objectMembers ?? []).compactMap { member in
        guard let value = member.value.stringValue, value != "none", value != "found" else { return nil }
        let name = member.key == "local" ? "本地" : ReleaseSource(rawValue: member.key)?.label ?? member.key
        return (name, value)
    }
}

/// 按实际可选卡片计算结果，空候选且有来源故障时可重试。
public func outcomeOf(_ candidates: [ReleaseCandidate], sources: JSONValue = .object([])) -> Outcome {
    guard let first = candidates.first else {
        let note = failedSources(sources)
        return note.isEmpty ? .none(note: "") : .unavailable(note: note)
    }
    let group = indistinctGroup(candidates).count
    let lead: String
    if candidates.allSatisfy({ identityFromCandidate($0).text("catalogKind") == "digital" }) { lead = "digital" }
    else if sources.text("local") == "found" { lead = "本地已确认" }
    else if candidates.allSatisfy({ sourceOf($0.id) != .musicbrainz }) { lead = sourceOf(first.id).label + " 找到" }
    else { lead = "找到" }
    return .found(count: candidates.count - max(group - 1, 0), note: failedNames(sources), lead: lead)
}

/// 将服务端错误按网页口径分成可重试和输入错误。
public func failureOf(_ error: any Error, timedOut: Bool = false) -> Outcome {
    if timedOut || (error as? APIError) == .timedOut { return .unavailable(note: "查询超时") }
    let status: Int?
    switch error {
    case APIError.validationFailed(let r), APIError.conflict(let r), APIError.idempotencyMismatch(let r),
         APIError.httpError(let r), APIError.serverError(let r): status = r.statusCode
    case APIError.requiresLogin: status = 401
    default: status = nil
    }
    let message = error.localizedDescription
    if status == nil || (status ?? 0) >= 500 || message.contains("暂时不可用") { return .unavailable(note: "") }
    return .invalid(message: message)
}
