// 移植 web/src/forms/record/useReleaseLookup.ts、CopyCard、PackageReview 与 MoneySection 的录入字段更新。
import Foundation
import ObiCore

extension RecordEntryModel {
    /// 进入手动录入，带上已输入号码和副本观察。
    public func enterManual(_ kind: EntryKind) {
        guard manualOffered else { return }
        let current = draft.releaseInfo
        if !identityOf(current).isEmpty && isDigitalReference(current) { return }
        resetOperations()
        lastQuery = nil
        flow = flowStep(flow, .reset)
        verifiedID = ""
        keptIdentity = .emptyObject
        verification = .verified
        let format = reportedMedium(current) != nil ? current.text("format") : lookupMedium.medium?.format ?? ""
        barcode = barcode.trimmed
        catalogNumber = catalogNumber.trimmed
        draft.releaseInfo = copyEvidence(current).overlay(current.retaining(["edition"]))
            .overlay(textFields(["barcode": barcode, "catalogNumber": catalogNumber, "format": format]))
            .overlay(identityFromId("")).overlay(entryFlags(isOffline || lockPending ? .pending : kind))
    }

    /// 更改手动录入类型，数字参考和离线待核对受锁定规则约束。
    public func setEntryKind(_ kind: EntryKind) {
        guard let entryKind, kind != entryKind, !isDigitalReference(draft.releaseInfo),
              kind == .pending || !lockPending else { return }
        draft.releaseInfo = draft.releaseInfo.overlay(entryFlags(kind))
    }

    /// 退出手动录入，保留已填标题和累计的查询次数。
    public func leaveManual() {
        guard entryKind != nil else { return }
        draft.releaseInfo = draft.releaseInfo.overlay(textFields(["manualRelease": "", "pendingRelease": "", "unofficial": ""]))
    }

    /// 按实物确认介质。
    public func chooseMedium(_ medium: Medium) {
        guard reportedMedium(draft.releaseInfo) != medium else { return }
        var info = draft.releaseInfo.withText("format", medium.format)
        if entryKind != nil { info = info.with("media", .array([])) }
        else if draft.version.isEmpty { draft.version = initialPackaging(info) }
        draft.releaseInfo = info
    }

    /// 确认实物地区。
    public func setRegion(_ code: String) {
        let info = draft.releaseInfo.withText("countryOverride", regionCode(code))
        draft.releaseInfo = info
        draft.pressing = copyPressing(info)
    }

    /// 采用实物包装预设或录入其他包装原文。
    public func setPackaging(label: String) {
        let prior = draft.packaging ?? .emptyObject
        if let preset = PACKAGING_PRESETS.first(where: { $0.label == label }) {
            draft.version = preset.label
            draft.packaging = prior.overlay(preset.spec)
        } else {
            guard !label.trimmed.isEmpty else { return }
            let structure = ["structure", "thickness", "panels", "pockets", "pocketOpening", "holder",
                             "tray", "discs", "miniLP", "slipcase", "size"]
            draft.version = label
            draft.packaging = .object((prior.objectMembers ?? []).filter { !structure.contains($0.key) })
        }
        draft.releaseInfo = draft.releaseInfo.withText("packaging", draft.version)
    }

    /// 明确实物侧标。
    public func setObi(_ value: String) { draft.obi = value }

    /// 设置版次说明。
    public func setEdition(_ value: String) {
        let info = draft.releaseInfo.withText("edition", value)
        draft.releaseInfo = info
        draft.pressing = copyPressing(info)
    }

    /// 设置专辑名。
    public func setTitle(_ value: String) { draft.title = value }
    /// 设置艺人。
    public func setArtist(_ value: String) { draft.artist = value }
    /// 设置买入金额。
    public func setPrice(_ value: String) { draft.price = typedAmount(value, integer: draft.currency == .jpy) }
    /// 设置买入日期。
    public func setDate(_ value: String) { draft.date = value }
    /// 设置购买渠道。
    public func setLocation(_ value: String) { draft.location = value }
    /// 设置买入运费。
    public func setBuyPostage(_ value: String) { draft.buyPostage = typedAmount(value, integer: draft.currency == .jpy) }
    /// 设置优惠。
    public func setCoupon(_ value: String) { draft.coupon = typedAmount(value, integer: draft.currency == .jpy) }
    /// 设置杂费。
    public func setFees(_ value: String) { draft.fees = typedAmount(value, integer: false) }

    /// 更新币种，切换到日元时按网页规则取整。
    public func setCurrency(_ value: Currency) {
        draft.currency = value
        if value == .jpy {
            draft.price = roundedYen(draft.price)
            draft.buyPostage = roundedYen(draft.buyPostage)
            draft.coupon = roundedYen(draft.coupon)
        }
    }

    /// 设置入库位置。
    public func setStatus(_ value: String) { draft.status = value }
    /// 设置副本备注。
    public func setNote(_ value: String) { draft.note = value }
    /// 设置专辑共享备注。
    public func setNoteAlbum(_ value: String) { draft.noteAlbum = value }
    /// 设置存放位置。
    public func setStorage(_ value: String) { draft.storage = value }
    /// 设置副本的黑胶规格。
    public func setVinyl(_ value: JSONValue?) { draft.vinyl = value }

    /// 设置已准备好的封面及其来源。
    public func setCover(_ cover: String?, source: JSONValue? = nil) {
        coverAuto = false
        draft.cover = cover
        draft.coverSource = source
    }

    private func typedAmount(_ value: String, integer: Bool) -> String {
        let raw = integer ? String(value.prefix { $0 != "." }).replacingRegex("[^0-9]", with: "") : value
        return raw.replacingRegex("^0+(?=[0-9])", with: "")
    }
}
