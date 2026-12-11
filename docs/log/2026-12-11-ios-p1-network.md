# 2026-12-11 · iOS P1 ObiNetwork

- **作者**：GPT-6.2-Sol
- **范围**：`ios/ObiKit/Sources/ObiNetwork/`、`ios/ObiKit/Tests/ObiNetworkTests/`、CHANGELOG。

## 改了什么

- 通过健康接口检查 `apiLevel`，验证应用 OAuth 的资源、issuer 和端点均在选定服务器。以调用方提供的私有 scheme 动态注册，使用系统随机数生成 state 和 S256 PKCE 参数。回调校验地址、state、iss 和授权结果。
- Keychain 按 origin 单项保存完整凭据。每个 origin 的 `TokenProvider` 让并发调用等待同一次续期，保存成功后再返回新令牌。迟到的旧令牌 401 复用已经保存的令牌，`invalid_grant` 或单次授权到期会清除凭据并要求重新登录。
- API 仅在 Bearer `invalid_token` 时续期后重试一次。写入复用原始 JSON 字节及 UUID，保留回执头和服务器错误内容。同步传递不透明游标、原始 JSON 和 ETag，支持 304。

## 出现的问题

- 当前 macOS 沙箱阻止写入默认 SwiftPM 缓存并启动其内层沙箱，测试进程也无法访问数据保护 Keychain。
- 新 worktree 缺少前端构建产物，治理文档检查最初报告 14 处失效路径。P0 两个 HTTP 测试模块无法绑定回环端口。

## 怎么解决的

- 将 SwiftPM 缓存和模块缓存指向工作树的 `.build`，禁用 SwiftPM 自身的内层沙箱。Swift 6 以 warnings-as-errors 运行测试，ObiNetwork 22 项通过、Keychain 1 项根据探测结果跳过。URLProtocol 桩覆盖发现、注册、回调、换令牌、并发续期、写入重放和条件同步，内存存储契约测试通过。
- 使用同一锁文件对应的已有依赖，在本工作树构建前端产物后重新检查文档。治理文档检查 33 个文件、0 处问题。Python 的幂等及增量同步 17 项通过。OAuth 和 P0 端到端的 9 项在建测试服务器时被沙箱拒绝。
- 用 iPhoneOS SDK 以 warnings-as-errors 编译 `ObiNetwork`，目标为 iOS 26。

## 可能带来的新问题

- 服务端轮换成功但写入 Keychain 失败时，当前 provider 保留新凭据并重试写入，避免重放旧令牌。若服务端已轮换但续期响应没有抵达手机，调用方再次尝试续期时可能触发 P0 的整组撤销。
- 回环 HTTP 由客户端地址校验放行，当前 P0 服务端仍需 HTTPS 公网源才能开启应用 OAuth。App 层负责实际浏览器审批和 iPhone 钥匙串验收。

## 过渡检查

无容器变化（未改 web/src）。
