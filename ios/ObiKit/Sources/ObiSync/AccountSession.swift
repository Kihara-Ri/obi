// 登录、恢复、退出：把发现 → 注册 → 授权 → 换令牌串起来，并打开对应的 LedgerModel。接口定稿，实现由 W2-A 填写。
import Foundation
import ObiNetwork

/// App 启动与登录入口。数据目录由 App 传入（Application Support 下的子目录），里面存账户信息、副本文件、队列文件。
@MainActor
public struct AccountSession {
    /// App 的数据目录。
    public let directory: URL
    /// 令牌存储；真机用钥匙串，测试用内存。
    public let tokens: any TokenStore
    /// 私有回调 scheme（App 的 Bundle ID，例如 `io.github.example.obi`），由 App 从 Info.plist 读出传入。
    public let callbackScheme: String
    /// 动态注册时报给服务器的名字，会显示在服务器设置页「MCP 服务」的连接列表里。
    public let clientName: String

    /// 创建入口。
    public init(directory: URL, tokens: any TokenStore, callbackScheme: String, clientName: String) {
        self.directory = directory
        self.tokens = tokens
        self.callbackScheme = callbackScheme
        self.clientName = clientName
    }

    /// 启动时调用：有已保存的账户就打开它的账本（先读本地副本，不等网络）；没有返回 nil，界面进登录页。
    public func restore() -> LedgerModel? { nil }

    /// 用户输入服务器地址后登录：发现、注册（同一服务器复用已注册的 client_id）、弹出系统登录页、
    /// 换令牌、保存账户，返回已打开并开始首次整份同步的账本。错误为 `SignInError` 或 `APIError`。
    public func signIn(address: String, web: any WebAuthenticating) async throws -> LedgerModel {
        throw SignInError.failed("未实现")
    }

    /// 授权失效后在同一服务器上重新登录，保留本地副本与队列。
    public func reauthorize(_ model: LedgerModel, web: any WebAuthenticating) async throws {}

    /// 退出：尽力撤销令牌、删除钥匙串条目、账户信息与本地副本。队列里还有未发送的操作时由界面先确认。
    public func signOut(_ model: LedgerModel) async {}
}
