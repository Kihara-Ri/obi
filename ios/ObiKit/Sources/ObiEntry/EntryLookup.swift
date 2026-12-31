// 移植 web/src/forms/record/useReleaseLookup.ts 与 useBarcodeRecheck.ts 的查询、退避及条码复核。
import Foundation
import ObiCore
import ObiNetwork

struct SearchWork {
    let kind: QueryKind
    let medium: LookupMedium
    let value: String
    let task: Task<Outcome?, Never>
}

extension RecordEntryModel {
    func resetOperations() {
        sequence += 1
        searching?.task.cancel()
        searching = nil
        selection?.cancel()
        selection = nil
        recheck?.cancel()
        recheck = nil
        searchedBarcode = ""
        busy = false
        if coverBusy { coverStatus = "" }
        coverBusy = false
        candidates = []
        message = ""
        sourceStates = .emptyObject
        retryingSource = ""
        previous = nil
        queried = nil
        switch flow.state {
        case .searching, .choosing, .invalid: flow = flowStep(flow, .reset)
        default: break
        }
    }

    /// 切换查询方式。
    public func setMode(_ next: QueryKind) {
        guard next != mode else { return }
        resetOperations()
        lastQuery = nil
        mode = next
        verification = .verified
    }

    /// 更新条码，防抖后自动查询或复核绑定。
    public func changeBarcode(_ raw: String) {
        let next = raw.nfkc.replacingRegex("[^0-9]", with: "")
        guard next != barcode else { return }
        resetOperations()
        lastQuery = nil
        updateBarcode(next)
        guard verification == .pending else { return }
        recheck = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(550)) }
            catch { return }
            await self?.recheckBarcode(next)
        }
    }

    private func updateBarcode(_ next: String) {
        barcode = next
        let prior = draft.releaseInfo
        draft.releaseInfo = prior.withText("barcode", next)
        if entryKind != nil { return }
        verification = .pending
        if !identityOf(prior).isEmpty {
            keptIdentity = prior.retaining(["regionCandidates", "alternateReleaseIds", "catalogKind"])
        }
        draft.releaseInfo = draft.releaseInfo.overlay(identityFromId(""))
    }

    /// 更新唱片编号，号码改变时使旧绑定失效。
    public func changeCatalogNumber(_ value: String) {
        guard value != catalogNumber else { return }
        resetOperations()
        lastQuery = nil
        updateNumber(value)
    }

    private func updateNumber(_ value: String) {
        catalogNumber = value
        let prior = draft.releaseInfo
        if entryKind != nil { draft.releaseInfo = prior.withText("catalogNumber", value) }
        else if value != prior.text("catalogNumber") {
            verifiedID = ""
            keptIdentity = .emptyObject
            draft.releaseInfo = prior.overlay(identityFromId("")).with("tracklist", .array([])).with("media", .array([]))
        }
    }

    /// 更新查询介质，按新介质重查最近已提交且未编辑的号码。
    public func setLookupMedium(_ next: LookupMedium) async {
        guard next != lookupMedium else { return }
        let query = lastQuery
        resetOperations()
        lookupMedium = next
        if let query { _ = await search(kind: query.kind, value: query.value) }
    }

    /// 用当前输入查询。
    @discardableResult public func lookup() async -> Outcome? {
        let text = queryText
        guard !text.trimmed.isEmpty else { return nil }
        if mode == .catalog {
            let compact = text.nfkc.replacingRegex(#"[‐‑‒–—―−]"#, with: "-")
                .replacingRegex(#"[\s-]"#, with: "")
            if barcodeError(compact).isEmpty { return await scanBarcode(compact) }
        }
        return await search(kind: mode, value: text)
    }

    /// 查询完整条码或编号，相同的进行中查询共用一次请求。
    @discardableResult public func search(kind: QueryKind, value raw: String) async -> Outcome? {
        let value = raw.trimmed
        let medium = lookupMedium
        if let work = searching, work.kind == kind, work.value == value, work.medium == medium {
            return await work.task.value
        }
        resetOperations()
        mode = kind
        if kind == .barcode && barcode != value { updateBarcode(value) }
        if kind == .catalog && catalogNumber != value { updateNumber(value) }
        let invalid = kind == .barcode ? barcodeError(value)
            : (2...80).contains(value.utf16.count) ? "" : "请输入完整的唱片编号"
        if !invalid.isEmpty {
            lastQuery = nil
            let outcome = Outcome.invalid(message: invalid)
            flow = flowStep(flow, .result(kind: kind, outcome: outcome))
            if verification == .pending { verification = .failed }
            return outcome
        }
        lastQuery = (kind, value)
        flow = flowStep(flow, .start(kind: kind, query: value))
        let stamp = sequence
        let task = Task { [weak self] in
            await self?.runSearch(kind: kind, value: value, medium: medium, stamp: stamp)
        }
        searching = SearchWork(kind: kind, medium: medium, value: value, task: task)
        return await task.value
    }

    private func runSearch(kind: QueryKind, value: String, medium: LookupMedium, stamp: Int) async -> Outcome? {
        var retry = 0
        while sequence == stamp && !Task.isCancelled {
            let outcome: Outcome
            let list: [ReleaseCandidate]
            do {
                if isOffline { throw APIError.networkUnavailable(.notConnectedToInternet) }
                let response = try await (kind == .barcode ? catalog.barcode(value, medium: medium)
                                          : catalog.catalogNumber(value, medium: medium))
                list = collapseSame(response.candidates)
                if sequence == stamp { sourceStates = response.sources; queried = (kind, value) }
                outcome = outcomeOf(list, sources: response.sources)
            } catch {
                list = []
                outcome = failureOf(error)
            }
            guard sequence == stamp && !Task.isCancelled else { return nil }
            if case .unavailable = outcome, retry < retryDelays.count, !isOffline {
                flow = flowStep(flow, .retry(kind: kind, retry: retry + 1))
                do { try await Task.sleep(for: retryDelays[retry]) }
                catch { return nil }
                retry += 1
                continue
            }
            searching = nil
            if kind == .barcode {
                searchedBarcode = value
                if verification == .pending { verification = .failed }
                if case .none = outcome { mode = .catalog; catalogNumber = "" }
            }
            candidates = list
            flow = flowStep(flow, .result(kind: kind, outcome: outcome))
            return outcome
        }
        return nil
    }

    /// 取消当前查找或选择，丢弃可能迟到的结果。
    public func cancelSearch() {
        resetOperations()
        lastQuery = nil
        flow = flowStep(flow, .reset)
        if verification == .pending { verification = .failed }
    }

}
