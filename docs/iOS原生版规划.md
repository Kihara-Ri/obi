# iOS 原生版规划（2026-12-11，范围已定案，见第 7 节）

> 阶段性计划：定案后拆成 D- 决策与契约文档，本文件随即删除（见 [README](README.md) 开头约定）。

## 1. 结论先行

- **服务器仍是唯一权威**。金额（Decimal、分摊尾差、成本缺失 = null）、录入必填（D-064）、批次编号（D-065）、审计与事务全在 Python 里，iOS 不重写一遍业务规则，只做「本地只读副本 + 待发命令队列」。
- **iOS 不走安卓那条路**（WebView + Pyodide 本机后端 + 网页补丁，D-019 / D-023）：App Store 规则不允许下载可执行代码热更新，也不符合「尽量原生」。iOS 用 SwiftUI 全原生界面，界面口径照搬 [界面与功能定案](界面与功能定案.md)。
- **同步 = 增量拉取 + 幂等命令推送**，不做 CRDT、不用 CloudKit（数据只放在自己的服务器上）。服务端要补三样东西：持久变更游标、持久幂等键、给原生应用的 OAuth 权限。
- **iOS 端零第三方依赖**（与红线 1 同一精神）：SwiftUI、SwiftData、Swift Charts、VisionKit、App Intents、WidgetKit 全是系统框架。
- **只支持 iOS 26、只做 iPhone、用免费开发者账号自装**；没做成原生的功能就不在应用里出现，继续在网页端用（第 7 节）。

## 2. 现状里能直接复用的

| 已有 | 位置 | iOS 怎么用 |
| --- | --- | --- |
| 文档行 + `revision` 乐观锁 | `storage.py` `Store.put` / `save`（`revision` 不符即拒） | 离线命令带上基线 revision，冲突由服务端判定 |
| `/api/state` ETag + 增量 | `server/state_sync.py` | 第一阶段直接用；但快照只在内存存 8 份，重启即整份下发，不适合长时间离线的手机，第二阶段换持久游标 |
| OAuth 授权服务器 + 同意页 | `server/oauth_*.py`、`static/oauth-consent.*` | 原生应用做 PKCE 公共客户端，`ASWebAuthenticationSession` 打开同意页，TOTP 登录也在里面完成 |
| 条码 / 编号查询 | `POST /api/catalog/barcode` 等 | 扫码在本机，查询仍走服务端（MusicBrainz 节流、Discogs、NDL 都在服务端） |
| 照片暂存 | `/api/photos/stage`、`/api/photo/<id>/<n>` | 后台 `URLSession` 上传 |
| 标签 PDF | `core/label-sheet.ts`（前端生成） | 原生改用 PDFKit + AirPrint |
| 本机写回执思路 | D-041 | 扩展为服务端持久幂等（D-041 明说服务器请求不走此协议，这里正式补上） |

## 3. 同步设计

### 3.1 拉（服务器 → iPhone）

已实现（P0，D-066）：`GET /api/sync/changes?since=<cursor>`，契约见 [HTTP 接口一览](HTTP接口一览.md#持久增量同步)。

- 不在写入点埋变更日志，而是对 `/api/state` 的派生整行做摘要比对，持久索引在 `sync-index.sqlite3`：汇率到账改了成本这类「库里没写、派生值变了」的行也会下发。
- 客户端只保存并原样回传响应里的 `cursor`；`reset: true` 时整表替换，否则按 `put` / `drop` / `order` 拼装。数据目录整体回滚后旧游标自动整份重拉。
- 汇率、派生字段（成本、利润）由服务端算好随行下发，iOS 只显示；没算出来就是 null，显示「—」，不当 0（红线 3）。

触发时机：前台进入、下拉刷新、`BGAppRefreshTask`（系统决定频率，约每几十分钟）、本地命令发送成功后。

### 3.2 推（iPhone → 服务器）

- 每个写操作在本地生成**命令**：`{opId: UUID, kind: "record.save" | "sale.create" | …, body, baseRevision}`，存进本地队列（SwiftData），按顺序串行发送，复用现有写接口的请求体。
- 请求头 `Idempotency-Key: <opId>`（已实现，见 [HTTP 接口一览](HTTP接口一览.md#写请求幂等)）：回执**与业务写入同一事务提交**，同一 opId 重发原样重放响应（带 `Idempotent-Replay`），不会重复入账；只有占位回执时回 `{"ok":true,"replayed":true}`，客户端整份同步。重发必须用原路径和原始 JSON 字节。回执保留 30 天。
- 失败分三类：网络错误 → 保留重试；`409`/revision 冲突 → 移到「待处理」，并排显示「你的修改 / 服务器现在」，由用户选「按现在的重做」或「放弃」；`400` 校验错误 → 同样进「待处理」，原样显示服务端文案。**涉及金额的命令永不自动合并。**
- 本地乐观显示：只对「新增副本」「改备注 / 位置」这类不涉及派生金额的操作先显示，标「待同步」；卖出、合单、发货等财务命令只显示「已排队」，等服务端结果回来再更新数字。

### 3.3 离线能做什么（建议，待定）

| 操作 | 离线 | 说明 |
| --- | --- | --- |
| 浏览库存 / 在途 / 售出 / 统计 / 委托 | ✅ | 封面与照片本地缓存 |
| 扫码新增 | ✅（受限） | 与 D-064 一致：没网直接可手动录入，类型锁「待核对」；联网后提示去核对 |
| 拍实物照片 | ✅ | 排队上传 |
| 改备注、位置、标签 | ✅ | |
| 卖出、合单、发货、退货 | ⚠️ 排队 | 需要汇率与分摊，服务端执行时才定数，界面不显示预估金额 |
| 条码查发行版、封面搜索、采购评估 | ❌ | 依赖外部资料库 |

## 4. 原生能力清单

| 场景 | 原生能力 | 优先级 |
| --- | --- | --- |
| 条码优先录入 | VisionKit `DataScannerViewController`（EAN/UPC，连续扫多张），触感反馈 | P1 |
| 侧标 / 封底找品番 | Vision 文字识别（日文），只提取候选编号，仍需用户确认（不按标题猜） | P2 |
| 实物照片 | 相机 + `PhotosPicker`，HEIC 压缩后上传 | P1 |
| 登录 | `ASWebAuthenticationSession` + PKCE；令牌存 Keychain；Face ID / 密码锁应用 | P0 |
| 主屏 / 锁屏小组件 | WidgetKit：库存数、在途批次、本月利润（成本已知部分） | P2 |
| 快捷指令 / Siri | App Intents：「查这张有没有买过」「记一张买入」「今天发货的批次」 | P2 |
| 全局搜索 | Core Spotlight 索引专辑、艺人、批次号（如 261209-07） | P2 |
| 分享进来 | Share Extension：从闲鱼 / 浏览器分享链接或截图 → 生成「待确认买入」草稿 | P3 |
| 统计图 | Swift Charts（替代 `LedgerChart`） | P1 |
| 标签打印 | PDFKit 生成 A4 贴纸页 + AirPrint，`QuickLook` 预览 | P3 |
| 在途追踪 | Live Activity：发货批次在锁屏 / 灵动岛（本地更新，见 §6 推送限制） | P3 |
| 试听 | MusicKit 按条码 / MBID 找 Apple Music 条目 | P4 |
| 3D 唱片 | RealityKit / USDZ Quick Look——依赖 Album Engine 能导出 USDZ，引擎侧先做 | P5 |
| 动效 | SwiftUI `matchedGeometryEffect`、`.animation` 统一走一份 `Motion.swift`（对应 tokens 的 dur / ease），减少动态效果时只淡入淡出 | 全程 |

## 5. 分阶段

| 阶段 | 内容 | 完成标准 |
| --- | --- | --- |
| **P0 服务端底座（已完成 2026-12-11）** | `/api/sync/changes` 持久增量；`Idempotency-Key` 幂等；`/api` 资源与 `app:ledger` 原生授权；`/api/health` 的 `apiLevel`；契约写在 HTTP 接口一览与 MCP 接入 | `tools/run_tests.py` 全绿，新增同步 / 幂等 / 恢复后重置的测试；样本库可整份 → 增量 → 恢复 → reset 全链路跑通 |
| **P1 只读 + 录入** | Xcode 工程（`ios/`），登录、整份 + 增量同步、库存 / 在途 / 统计浏览、扫码新增、拍照、命令队列 | 模拟器 + 真机：断网录入、恢复网络后入库，重复发送不重复入账 |
| **P2 交易与系统集成** | 卖出、合单、发货、批次号、委托与待确认买入；小组件、Spotlight、App Intents、品番 OCR | 与网页端同一样本库结果逐字段一致 |
| **P3 外围** | Share Extension、标签 PDF 打印、Live Activity、设置页（模块开关、MCP 连接列表只读） | |
| **P4–P5** | MusicKit、3D（等引擎） | |

某一阶段没做完的页面不在应用里放网页替身，入口直接不出现，用户去网页端用（定案 4）。

暂不做原生：Album Engine 插件安装、备份恢复、MCP 令牌签发等管理台功能——这些留在网页端（AGENTS「桌面是管理台」）。

## 6. 约束与风险

- **推送**：APNs 要 HTTP/2 + ES256 签名，Python 标准库都没有，与红线 1 冲突。P0–P3 不做推送，靠前台同步 + 后台刷新；真要推送，再单独决定是否允许一个仓库外的小中继。
- **权限兼容**：v3.16 / v3.17 遇到未知 scope 会整体拒绝（`server/client_scope_storage.py` 注释），新 scope 必须走 `laterScopes` 迁移路径，旧服务器不会因为新客户端崩。
- **schema**：`changes` / `op_receipts` 是新增表，旧备份可恢复；是否算「备份格式不兼容」（决定是否升主版本）需要定。
- **版本配对**：iOS 应用按 `apiLevel` 判断，服务器太旧时只读并提示升级服务器；服务器不得在同一 `apiLevel` 内改已有接口语义。
- **数据泄漏防线**：开发者 Team ID、Bundle ID 前缀、签名证书、`.p8` / `.p12` / `.mobileprovision`、服务器地址都不能进仓库。工程用 `ios/Config/Local.xcconfig`（未跟踪）注入；`.gitignore` 与 `tools/check-data-leak.sh` 的 FILE_RE / CONTENT_RE 同步加模式。
- **CI**：macOS 运行器构建 + 单元测试较贵，可只在 `ios/` 有改动时触发。
- **两套界面的一致性**：同一业务文案以服务端返回为准（错误、缺项提示），iOS 不另写判断；新增定案时网页与 iOS 都要落地，规则写进 [界面与功能定案](界面与功能定案.md) 同一节。

## 7. 用户定案（2026-12-11）

| # | 问题 | 定案 | 对规划的影响 |
| --- | --- | --- | --- |
| 1 | 最低系统版本 | **只支持 iOS 26** | 直接用最新 SwiftUI（Liquid Glass 外观）、SwiftData、App Intents，不写旧系统兼容分支 |
| 2 | 分发 | **免费 Apple 账号** | 见下方「免费账号的代价」 |
| 3 | 离线时卖出 / 合单 / 发货 | **可以排队** | 按 §3.2：离线记下、标「已排队」、不显示预估金额；联网后服务器算定，冲突进「待处理」 |
| 4 | 未原生化的页面 | **没做完就不提供** | 不嵌 WKWebView、不跳 Safari；入口随阶段逐个出现 |
| 5 | iPad | **只做 iPhone** | 只设 iPhone 目标设备；桌面管理继续用网页端 |

### 免费账号的代价（P1 开头先在 Xcode 实测确认）

- 签名 7 天过期，过期后应用打不开，需要连 Mac 用 Xcode 重新安装一次。重装不清应用数据；即使本地数据丢了，服务器是权威，重新同步即可。**未发出的离线命令只在手机上**，所以应用要在签名快到期前（第 6 天）提醒「还有 N 条没同步」。
- 没有 TestFlight 与自动更新；每次更新都要连 Mac 安装。
- 推送本来就不做（§6），不受影响。
- **小组件、分享扩展、实时活动都是扩展**，要和主应用共享数据就得用 App Groups。免费账号能否开 App Groups、扩展数是否占用免费账号的应用 / App ID 额度，规划阶段不确定，P1 第一周用一个空扩展实测。不行的话：小组件与分享扩展推迟到换付费账号时；App Intents（快捷指令）在主应用内运行，不依赖 App Groups，照常做。
- 设备上需要在「设置 → 通用 → VPN 与设备管理」信任一次开发者证书，并打开「开发者模式」。
