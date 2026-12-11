# Obi iOS 原生客户端

SwiftUI 原生应用，只支持 iOS 26、只做 iPhone（D-066）。服务器是唯一权威：手机保存本地只读副本，写操作排队发送，同步与授权协议见 [HTTP 接口一览](../docs/HTTP接口一览.md#持久增量同步)、[写请求幂等](../docs/HTTP接口一览.md#写请求幂等)、[原生应用授权](../docs/MCP接入.md#obi-原生应用授权)。

## 目录

- [`Obi.xcodeproj`](Obi.xcodeproj) 与 [`Obi/`](Obi/) 提供 iPhone 应用，包含登录、库存及副本详情、添加专辑、在途、运输与签收、交易、回收站、统计、账户和待处理队列。
- [`ObiTests/`](ObiTests/) 使用 Swift Testing 验证库存检索、统计口径、图片请求、录入表单、交易展示、流转确认语、批量条动作、库存工具条和上架队列反馈。
- `ObiKit/`：Swift 包，不含界面。`ObiCore` 是模型、金额与增量拼装（纯值类型），`ObiNetwork` 是服务器发现、OAuth 与接口调用，`ObiSync` 是登录入口、本地副本落盘、写操作队列与界面观察的 `LedgerModel`。`ObiEntry` 按 D-064 管理新增录入、资料库查询、照片压缩和保存正文。`ObiTrade` 负责交易表单、售出日汇率、写入正文及销售单读取。`ObiFlow` 提供运输和库存流转的请求、表单校验、回滚预检、上架请求和标签 PDF。`ObiShelf` 提供库存与回收站共用的检索、筛选、排序和分组，并汇总已知的服务器成本。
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

在库存点「选择」进入多选。「全选」只选中当前检索结果里的库存副本。在海外库存可「打包运输」或「加入已有包裹」。国内库存可「调回海外」，两个库存分组都可批量移入回收站。副本详情的「流转」可切换单张库存位置，服务器审计和副本版本确认移库后可「撤销」。

「在途」显示待处理包裹和最近六批签收。可展开副本、编辑包裹、确认签收或撤销；已签收批次还可从关联副本的「运回」进入。回滚受阻时可查看副本，售出中的副本在启用交易时可进入售出单登记退款或退货。带编号的在途包裹可以生成 A4 3 × 8 标签 PDF，通过系统分享保存或打印。设置 → 数据 → 回收站支持搜索、详情和逐张恢复。

运输和库存流转的写操作支持离线排队。队列状态显示「已排队」或「待处理」，包裹、编号和逐张费用分摊等服务器同步后显示。日元运输表单可查询发货日报价，已入账的费用由服务器返回。

服务器同步或新增录入契约变更后，在仓库根目录运行 `python3 tools/ios_contract_fixtures.py` 并提交更新后的样例。加 `--check` 可检查样例是否为最新版本。新增录入的 [record-needs.json](ObiKit/Tests/ObiEntryTests/Fixtures/record-needs.json) 同时由 Python、网页和 Swift 测试读取。

## 库存与上架

- 「国内」「海外」各显示张数。开启「购入记录」时，库存汇总显示已知总成本和成本待补张数。搜索可匹配购买渠道、存放位置与副本备注，也保留唱片编号和条码检索。
- 启用「二手交易」后，摘要下方常驻「全部／已上架／未上架」分段，显示当前范围内的上架与未上架张数。「已上架」先沿用库存排序，单独选择后记住该分段的排序，也可选择最近或最早上架。导航栏菜单提供介质、排序与「只看未核对」。筛选或搜索无结果时，点「显示全部」可复位。买入排序在浏览时按月分组，按艺人排序使用艺人组。显示方式和介质选择会记住。回收站共用介质筛选和基础排序。
- 启用「二手交易」后，可从库存列表左滑、卡片菜单或副本详情标记上架或取消上架。单张与批量共用平台选择。单张标记和编辑默认以半屏打开，也可上拉到全屏。已预定副本没有标记上架入口。详情的「上架」区可补填平台和商品链接，沿用原上架时间。可识别的闲鱼商品优先尝试打开闲鱼，唤起失败时打开保存的网址。
- 上架写入可离线排队，状态显示「已排队」。服务器拒绝后进入「待处理」，以同步结果更新上架状态和资料。编辑上架的 [listing-edit.json](ObiKit/Tests/ObiFlowTests/Fixtures/listing-edit.json) 由生成脚本通过真实路由验证请求、修订冲突与原上架顺序。

## 交易

- 启用「二手交易」后，从库存副本详情点「记录售出」。合单复用同一张表单并逐张定价。批量条接入入口是 `BundleSaleButton(recordIDs:)`，按库存选择顺序接收副本 ID。
- 在「交易」标签切换「售出中」和「交易记录」。角标是服务器账本的待确认收货笔数。售出中按售出日从早到晚排序，严格超过七天才提示。交易记录可筛选状态并搜索副本字段，汇总始终覆盖全部已完成交易。关闭「购入记录」后隐藏利润。
- 交易写入可离线排队。挂起的售出或已有订单操作显示「已排队」，并收起对应金额，服务器拒绝后可点「待处理」。日元在线使用售出日汇率预览，断网时显示「联网后由服务器折算」。分摊、入账金额和利润以同步结果为准。
- 闲鱼订单与结算来源从服务器快照读取。同步单锁定成交价，仍可按订单状态修改费用。副本详情中的「交易历史」保留各次销售、到账、利润和地址。

## 规则

- 不加第三方依赖。
- 金额只用 `Decimal`，从服务器的字符串解析；缺失是 `nil`，不当 0（红线 3）。
- 个人签名信息（Team ID、Bundle ID 前缀、服务器地址）只放未跟踪的 `ios/Config/Local.xcconfig`。
- 单文件不超过 200 行，文件顶部写用途注释。
