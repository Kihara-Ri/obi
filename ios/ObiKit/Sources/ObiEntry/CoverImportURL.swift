// 校验主动导入封面的图片网址，对照 web/src/forms/record/useCoverSearch.ts。
import Foundation

public enum CoverImportURL {
    public static func token(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URLComponents(string: text), url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil, !url.path.isEmpty,
              let host = url.host?.lowercased() else { return nil }
        let allowed = ["bcbits.com", "dzcdn.net", "mzstatic.com", "coverartarchive.org", "archive.org"]
        guard allowed.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        return text
    }
}
