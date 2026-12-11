# 2026-12-11 · iOS P1 账本副本与增量拼装

- **作者**：GPT-6.2-Sol
- **范围**：`ios/ObiKit/Sources/ObiCore/`、`ios/ObiKit/Tests/ObiCoreTests/`、CHANGELOG。

## 改了什么

- 有序 `JSONValue` 保存每行的全部字段、键序和数字原文。副本、发行资料、交易、运输、审计和模块提供只读视图。金额从服务器字符串精确解析成 `Decimal`，保留原文，空值维持缺失。
- `SyncChanges` 解码响应，`LedgerSnapshot.apply` 按 `reset`、`put`、`drop`、`order` 拼装三张表，整份替换附属状态。校验全部表后才更新游标。缺失或重复行 ID、未知或重复的顺序 ID、顺序遗漏都会抛错，供调用方重拉。
- 副本分组采用网页的 `shipping` 状态和跨境流通开关口径。上架标记留在库存里。关闭跨境流通时，收藏入口按原行序显示国内、海外和在途。分组按张计数，包裹和交易单仍可从各自的表读取。

## 出现的问题

- Foundation 的 Codable 键容器没有原始 JSON 字节，SwiftPM 默认缓存目录也超出工作树的写入权限。
- 新工作树缺少治理文档引用的前端产物。P0 HTTP 测试启动本机监听时被沙箱拒绝。

## 怎么解决的

- 网络入口使用 `SyncChanges(data:)`。JSON 字节编解码保留对象键序和数字原文，快照的 Codable 以紧凑 JSON 文本存放每个原始值。手写序列在每次拼装及重新读取快照后都逐字段比对。
- SwiftPM 缓存及模块缓存指向 `.build/`，使用 `--disable-sandbox` 避免 SwiftPM 在外层沙箱内再启动一层。Swift 6 把编译警告当错误，ObiCore 18 项测试及 ObiNetwork 原有占位测试通过。ObiCore 也通过模拟器架构编译。
- 恢复前端构建产物后，治理文档检查 33 个文件、0 处问题。治理文档、同步接口和同步恢复共 10 项 Python 测试通过。P0 HTTP 的两项测试均停在 `socket.bind()`，错误为 `Operation not permitted`。

## 可能带来的新问题

- 快照格式采用内部 Codable 表示。调用方与服务器交换 JSON 时使用字节接口。JSON 解析限制 256 层嵌套，避免不受控递归。
- 手写样例已覆盖账本拼装和本地持久化。本次验收到包测试和 iOS 模拟器架构编译。

## 过渡检查

无容器变化（未改 web/src）。
