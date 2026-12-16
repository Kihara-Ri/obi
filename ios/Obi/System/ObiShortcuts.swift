// 快捷指令只能请求打开界面或写入隔离的分享收件箱，不能入库或读取账本。
import Foundation
import AppIntents

struct ScanAlbum: AppIntent {
    static let title: LocalizedStringResource = "唱片店查重"
    static var supportedModes: IntentModes { .foreground }
    @MainActor func perform() async throws -> some IntentResult {
        QuickRequests.shared.pending = .scan
        return .result()
    }
}

struct AddAlbum: AppIntent {
    static let title: LocalizedStringResource = "添加专辑"
    static var supportedModes: IntentModes { .foreground }
    @MainActor func perform() async throws -> some IntentResult {
        QuickRequests.shared.pending = .add
        return .result()
    }
}

struct LookupAlbum: AppIntent {
    static let title: LocalizedStringResource = "查询发行版"
    static var supportedModes: IntentModes { .foreground }
    @MainActor func perform() async throws -> some IntentResult {
        QuickRequests.shared.pending = .lookup
        return .result()
    }
}

struct SaveToObi: AppIntent {
    static let title: LocalizedStringResource = "存入 Obi 分享收件箱"
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @Parameter(title: "文字或链接") var text: String
    static var parameterSummary: some ParameterSummary { Summary("将 \(\.$text) 存入 Obi") }
    func perform() async throws -> some IntentResult {
        guard let item = InboxItem(text) else { throw $text.needsValueError("请输入较短的文字或链接") }
        try item.save()
        return .result()
    }
}

struct ObiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ScanAlbum(), phrases: ["用\(.applicationName)查重"], shortTitle: "唱片店查重", systemImageName: "barcode.viewfinder")
        AppShortcut(intent: AddAlbum(), phrases: ["用\(.applicationName)添加专辑"], shortTitle: "添加专辑", systemImageName: "plus.circle")
        AppShortcut(intent: LookupAlbum(), phrases: ["用\(.applicationName)查询发行版"], shortTitle: "查询发行版", systemImageName: "magnifyingglass")
    }
}
