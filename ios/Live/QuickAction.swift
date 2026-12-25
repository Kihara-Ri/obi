// 主应用和小组件共用的固定入口。小组件只能请求打开，由主应用决定何时显示。
import AppIntents
import Observation

enum QuickAction: String, CaseIterable, Identifiable, Sendable {
    case scan, add, lookup, inbox
    var id: String { rawValue }

    /// 小组件的标识比主应用多一段 `.Widget`，跳转地址用主应用的标识。
    var url: URL {
        let id = Bundle.main.bundleIdentifier ?? "obi"
        let scheme = id.hasSuffix(".Widget") ? String(id.dropLast(".Widget".count)) : id
        return URL(string: "\(scheme)://quick/\(rawValue)")!
    }
}

@MainActor @Observable final class QuickRequests {
    static let shared = QuickRequests()
    var pending: QuickAction?
}

/// 快捷指令、控制中心和操作按钮共用。系统在主应用里执行它。
struct ScanAlbum: AppIntent {
    static let title: LocalizedStringResource = "唱片店查重"
    static var supportedModes: IntentModes { .foreground }
    @MainActor func perform() async throws -> some IntentResult {
        QuickRequests.shared.pending = .scan
        return .result()
    }
}
