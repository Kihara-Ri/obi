// 移植 web/src/forms/record/pickRelease.ts 与 ReleaseChoice.tsx 的新增发行版确认。
import Foundation
import ObiCore

extension RecordEntryModel {
    /// NDL 编号候选可经明确选择保留先前扫描的实物条码。
    public func confirmationBarcode(for candidate: ReleaseCandidate) -> String? {
        guard mode == .catalog, sourceOf(candidate.id) == .ndl, candidate.releaseInfo.text("barcode").isEmpty,
              barcodeError(barcode).isEmpty else { return nil }
        return barcode
    }

    /// 发行版确认按钮的文案。
    public func choiceLabel(for candidate: ReleaseCandidate) -> String {
        identityFromCandidate(candidate).text("catalogKind") == "digital" ? "使用作品资料" : "选用此版本"
    }

    /// 确认候选，可一并采纳同版分组或人工确认 NDL 的实物条码。
    public func choose(_ candidate: ReleaseCandidate, group: [ReleaseCandidate]? = nil,
                       confirmBarcode: Bool = false) async {
        holdResults(chosen: candidate.id)
        retryingSource = ""
        // 上一版自动配的图不代表这一版。
        if coverAuto && candidate.id != identityOf(draft.releaseInfo) {
            draft.cover = nil
            draft.coverSource = nil
            coverAuto = false
        }
        let explicit = confirmBarcode ? confirmationBarcode(for: candidate) : nil
        sequence += 1
        searching?.task.cancel()
        searching = nil
        selection?.cancel()
        recheck?.cancel()
        recheck = nil
        lastQuery = nil
        let stamp = sequence
        let observed = searchedBarcode
        let medium = lookupMedium
        busy = true
        message = "读取曲目与资料…"
        let findCover = draft.cover?.isEmpty ?? true
        coverBusy = findCover
        coverStatus = findCover ? "查找中…" : "保留现有封面"
        let work = Task { [weak self] in
            guard let self else { return }
            await self.adopt(candidate, group: group, explicit: explicit, observed: observed, medium: medium,
                              findCover: findCover, stamp: stamp)
        }
        selection = work
        await work.value
    }

    private func adopt(_ candidate: ReleaseCandidate, group: [ReleaseCandidate]?, explicit: String?,
                       observed: String, medium: LookupMedium, findCover: Bool, stamp: Int) async {
        async let image = matchIfNeeded(candidate, findCover: findCover)
        let identity = identityFromCandidate(candidate)
        var info = candidate.releaseInfo.overlay(identity)
        if !observed.isEmpty { info = info.withText("barcode", observed) }
        var detailUnavailable = false
        if info.text("barcodeConfirmedByUser") != "1" {
            do {
                let detail = try await catalog.releaseDetails(id: candidate.id, medium: medium)
                info = mergeCatalogDetails(info, detail)
            } catch {
                detailUnavailable = true
            }
        }
        guard stamp == sequence && !Task.isCancelled else { return }
        info = withLookupMedium(copyReleaseInfo(candidate, details: info), medium).overlay(copyEvidence(draft.releaseInfo))
        if let group { info = mergeGroup(info, candidate, group) }
        if let explicit {
            info = info.overlay(textFields(["barcode": explicit, "barcodeConfirmedByUser": "1"]))
        }
        applyRelease(candidate, info: info, group: group)
        message = detailUnavailable ? "曲目详情暂不可用" : ""
        busy = false
        let found = await image
        guard stamp == sequence && !Task.isCancelled else { return }
        if let found {
            if draft.cover?.isEmpty ?? true {
                if let cover = found.cover {
                    draft.cover = cover
                    draft.coverSource = found.coverSource
                    coverAuto = true
                }
                coverStatus = found.status
                if found.cover == nil { coverWanted += 1 }
            } else {
                coverStatus = "保留现有封面"
            }
        }
        coverBusy = false
        selection = nil
    }

    private func matchIfNeeded(_ candidate: ReleaseCandidate, findCover: Bool) async -> MatchedCover? {
        guard findCover else { return nil }
        return await catalog.matchCover(for: candidate)
    }

    private func applyRelease(_ candidate: ReleaseCandidate, info: JSONValue, group: [ReleaseCandidate]?) {
        let changed = candidate.id != identityOf(draft.releaseInfo)
        let reference = isDigitalReference(info)
        barcode = info.text("barcode")
        catalogNumber = info.text("catalogNumber")
        verifiedID = candidate.id
        keptIdentity = .emptyObject
        verification = .verified
        draft.title = displayReleaseTitle(candidate.title)
        if !candidate.artist.isEmpty { draft.artist = candidate.artist }
        if !reference {
            draft.version = initialPackaging(info)
            if changed { draft.packaging = nil }
        }
        if let group, info.text("countryOverride").isEmpty { draft.pressing = groupPressing(group) }
        else { draft.pressing = copyPressing(info) }
        draft.releaseInfo = info
        selectedRelease = candidate
        candidates = []
        searchedBarcode = ""
        flow = flowStep(flow, .reset)
        ask = EntryAsk(medium: reportedMedium(info) == nil, region: copyRegion(info).isEmpty)
    }
}
