// 移植 web/src/forms/record/useLookupResults.ts：单库重试，以及选定版本前那批结果的保留与返回。
import Foundation
import ObiCore

/// 选定版本前的那批结果。
public struct PreviousResults: Equatable, Sendable {
    /// 当时的候选列表。
    public let candidates: [ReleaseCandidate]
    /// 当时选中的候选。
    public let chosen: String
    let count: Int
    let note: String
    let lead: String
    let observed: String
}

extension RecordEntryModel {
    /// 有资料库没连上时才需要逐个列出。
    public var sourceRows: [(key: String, label: String, state: String)] {
        switch flow.state {
        case .choosing, .missed, .unavailable: break
        default: return []
        }
        let rows = (sourceStates.objectMembers ?? []).map { member in
            (key: member.key, label: ReleaseSource(rawValue: member.key)?.label ?? member.key,
             state: member.value.stringValue ?? "")
        }
        return rows.contains { $0.state != "found" && $0.state != "none" } ? rows : []
    }

    /// 只重试没连上的那个资料库，已经拿到的结果保留。
    public func retrySource(_ source: String) async {
        guard let query = queried, retryingSource.isEmpty else { return }
        let stamp = sequence
        let medium = lookupMedium
        retryingSource = source
        let response = try? await (query.kind == .barcode
            ? catalog.barcode(query.value, medium: medium, source: source)
            : catalog.catalogNumber(query.value, medium: medium, source: source))
        guard stamp == sequence else { return }
        retryingSource = ""
        guard let response else { return }
        let list = collapseSame(response.candidates)
        sourceStates = response.sources
        candidates = list
        flow = flowStep(flow, .result(kind: query.kind, outcome: outcomeOf(list, sources: response.sources)))
    }

    /// 回到选定前的那批结果，不联网。
    public func backToResults() {
        guard let previous else { return }
        candidates = previous.candidates
        searchedBarcode = previous.observed
        flow = flowStep(flow, .result(kind: mode, outcome: .found(count: previous.count, note: previous.note,
                                                                   lead: previous.lead)))
    }

    /// 收起返回来的列表，保留当前版本。
    public func keepChosen() {
        candidates = []
        searchedBarcode = ""
        flow = flowStep(flow, .reset)
    }

    /// 曲目详情没读到时单独重读，只补缺失字段。
    public func retryDetail() async {
        let id = identityOf(draft.releaseInfo)
        guard !id.isEmpty, !busy else { return }
        let stamp = sequence
        busy = true
        message = "补全资料中…"
        let detail = try? await catalog.releaseDetails(id: id, medium: lookupMedium)
        guard stamp == sequence else { return }
        busy = false
        guard let detail, identityOf(draft.releaseInfo) == id else { message = "曲目详情暂不可用"; return }
        draft.releaseInfo = mergeCatalogDetails(draft.releaseInfo, detail)
        message = ""
    }

    func holdResults(chosen: String) {
        guard case .choosing(let count, let note, let lead) = flow.state else { return }
        previous = .init(candidates: candidates, chosen: chosen, count: count, note: note, lead: lead,
                         observed: searchedBarcode)
    }
}
