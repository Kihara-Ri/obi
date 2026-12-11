# Obi iOS 原生客户端

SwiftUI 原生应用，只支持 iOS 26、只做 iPhone（D-066）。服务器是唯一权威：手机保存本地只读副本，写操作排队发送，同步与授权协议见 [HTTP 接口一览](../docs/HTTP接口一览.md#持久增量同步)、[写请求幂等](../docs/HTTP接口一览.md#写请求幂等)、[原生应用授权](../docs/MCP接入.md#obi-原生应用授权)。

## 目录

- [`Obi.xcodeproj`](Obi.xcodeproj) 与 [`Obi/`](Obi/) 提供 iPhone 应用，包含登录、库存及副本详情、添加专辑、在途、统计、账户和待处理队列。
- [`ObiTests/`](ObiTests/) 使用 Swift Testing 验证库存检索、统计口径、图片请求和录入表单辅助逻辑。
- `ObiKit/`：Swift 包，不含界面。`ObiCore` 是模型、金额与增量拼装（纯值类型），`ObiNetwork` 是服务器发现、OAuth 与接口调用，`ObiSync` 是登录入口、本地副本落盘、写操作队列与界面观察的 `LedgerModel`。`ObiEntry` 按 D-064 管理新增录入、资料库查询、照片压缩和保存正文。
- [`ObiKit/Tests/ObiCoreTests/Fixtures/`](ObiKit/Tests/ObiCoreTests/Fixtures/README.md)：由 [`tools/ios_contract_fixtures.py`](../tools/ios_contract_fixtures.py) 从固定样本库生成的契约样例，供手机端逐步核对拼装结果与服务器的三张表是否一致。

## 构建与测试

使用 Xcode 26 或更高版本打开 `ios/Obi.xcodeproj`，选择共享 scheme `Obi`。从仓库根目录可以编译模拟器应用和测试包。

```bash
xcodebuild -project ios/Obi.xcodeproj -scheme Obi \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath ios/.build/DerivedData build
xcodebuild -project ios/Obi.xcodeproj -scheme Obi \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath ios/.build/DerivedData build-for-testing
```

真机安装前，把 [签名配置示例](Config/Local.xcconfig.example) 复制为 `ios/Config/Local.xcconfig`，填入自己的 Team ID 和 Bundle ID。OAuth 回调地址为 `<Bundle ID>:/oauth`。Xcode 的 Debug 预览使用内置样例，可离线查看浏览页。

```bash
cd ios/ObiKit && swift test
```

包测试在 macOS 上运行，不需要模拟器。

在库存右上角点「添加」，可按条码或唱片编号检索，也可断网后用「手动录入」先保存待核对副本。保存后，库存显示「待同步」或「需处理」，其中「需处理」可打开设置的待处理队列。

账本同步、资料库、封面和实物照片共用当前连接的 `LedgerModel.apiClient`。资料库与图片每次请求都读取当前连接。访问令牌到期时，共享的 `TokenProvider` 合并并发续期。网络超时或不可达可以重试，授权失效才会使状态条显示「需要重新登录」。

同步成功后，若服务端快照列出缺失汇率日期，客户端用共享连接调用 `POST /api/rates/prepare`。准备是只读请求，完成后补拉服务器算好的成本与利润。同一组日期有 300 秒节流，失败或无进展时安排 300.1 秒重试，另按快照的 `retryAt` 补拉。网络失败静默处理，进入后台、切换连接或退出时取消准备和定时器。

录入时把同步到的模块开关传给 `RecordEntryModel`。界面绑定模型的输入和缺项，扫码时调用 `scanBarcode`。保存时把 `save()` 返回的路径、正文和摘要传给 `LedgerModel.enqueue`；库存可以读取 `pendingNewRecords`。照片以 JPEG 内嵌在正文中，随操作原样持久化和重发。

服务器同步或新增录入契约变更后，在仓库根目录运行 `python3 tools/ios_contract_fixtures.py` 并提交更新后的样例。加 `--check` 可检查样例是否为最新版本。新增录入的 [record-needs.json](ObiKit/Tests/ObiEntryTests/Fixtures/record-needs.json) 同时由 Python、网页和 Swift 测试读取。

## 规则

- 不加第三方依赖。
- 金额只用 `Decimal`，从服务器的字符串解析；缺失是 `nil`，不当 0（红线 3）。
- 个人签名信息（Team ID、Bundle ID 前缀、服务器地址）只放未跟踪的 `ios/Config/Local.xcconfig`。
- 单文件不超过 200 行，文件顶部写用途注释。
