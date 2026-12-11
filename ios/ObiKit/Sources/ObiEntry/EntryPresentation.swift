// 对照 web/src/forms/record/ReleaseLookupSection.tsx 与 core/lookup.ts，提供查询区的绑定值。
extension RecordEntryModel {
    /// 共用查询框的值。
    public var queryText: String { mode == .barcode ? barcode : catalogNumber }

    /// 共用查询框的提示。
    public var queryPlaceholder: String {
        mode == .catalog && !barcode.isEmpty ? "唱片编号，如 SRCL-1234" : "条码或唱片编号"
    }

    /// 当前是否正在查询或退避。
    public var isSearching: Bool {
        if case .searching = flow.state { return true }
        return false
    }

    /// 正在查询的来源，供进度行显示。
    public var lookupSources: [ReleaseSource] {
        guard case .searching(let kind, _) = flow.state else { return [] }
        return ObiEntry.lookupSources(kind, medium: lookupMedium)
    }

    /// 查询区当前是否应该提供手动录入入口。
    public var canEnterManual: Bool {
        guard manualOffered, entryKind == nil, !busy, verification != .pending else { return false }
        return [.missed, .unavailable, .idle, .invalid].contains(phase)
    }

    /// 手动录入时是否可以返回查询，数字参考仍保留作品身份。
    public var canLeaveManual: Bool {
        phase == .entry && identityOf(draft.releaseInfo).isEmpty && !busy && verification != .pending
    }
}

/// 对照服务器发起检索的资料库，用于进度提示。
public func lookupSources(_ kind: QueryKind, medium: LookupMedium) -> [ReleaseSource] {
    var sources: [ReleaseSource] = [.musicbrainz, .discogs]
    if medium == .cd || medium == .auto { sources += kind == .barcode ? [.deezer, .itunes] : [.ndl] }
    return sources
}
