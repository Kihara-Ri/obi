// 用查询选中的版本启动现有录入流程，对照 web/src/pages/LookupPage.tsx 与 forms/record/pickRelease.ts。
import ObiCore

extension RecordEntryModel {
    /// 使用已合并的发行详情，封面及实物确认仍由录入处理。
    public func prefillCatalogRelease(_ candidate: ReleaseCandidate, details: JSONValue, medium: LookupMedium) async {
        // 录入仍统一通过 choose 核对资料并匹配封面，详情由服务端现有缓存复用。
        let selection = ReleaseCandidate(candidate.json.with("releaseInfo", details))
        await setLookupMedium(medium)
        await choose(selection)
    }
}
