# 2026-12-09 · MCP 服务设置重做：连接方式 + 合一的连接列表

- **作者**：Claude
- **范围**：`web/src/components/McpSettings/`（`McpSettings` 重写；新 `McpConnection`、`useMcp`；`McpIssueForm` 支持改权限；`scopes.ts` 加连接合并与时间文字；删 `McpGrants`）；`server/mcp_activity.py`（新）、`mcp_server.py`、`oauth_store.py`（grants 带 `lastUsed`）、`client_api.py`（clients 带 `lastUsed`）；测试 `tests/test_mcp_agent_reads.py`、`web/tests/browser/record-correction-acceptance.mjs`、`web/tests/mcp-scopes.test.mjs`、`web/tests/browser/oauth-acceptance.mjs`；REGISTRY、CHANGELOG、`docs/MCP接入.md`、`对外令牌.md`、`HTTP接口一览.md`、`接口场景指南.md`、`使用说明.md`

## 改了什么
上一轮出了草图，用户在补完 MCP 接口缺口后选「做设置界面」：
- 行头：副标题「N 个连接 · X 前活动」，标签「可用 / 不可用」。
- 连接方式：`Seg` 切「Claude Code」（复制 `claude mcp add --transport http obi <地址>`）/「其他客户端」（复制地址），下面一句说明审批流程。
- 已连接：网页授权和手工令牌合成一张列表，按最近活动排序。每项头像（网页授权紫、手工令牌绿）、来源（网页授权 · 长期 / 还剩 N 分钟；手工令牌 · 签发于 日期）、最近活动、权限短标签（可写的橙色）。点开：每项权限只读 / 可写，批准 / 签发时间，最近活动，有效期和回调地址（网页授权），按钮（改权限、换令牌、撤销；撤销两步）。原来授权卡上的回调地址 + 客户端编号堆在一行，现在只在详情里显示回调地址。
- 「高级 · 手工令牌」折叠区去掉，底部「+ 签发手工令牌」原地展开表单；旧单功能令牌文件只留一行提示。
- 两个列表原来各自请求，现在 `useMcp` 并行读、窗口获得焦点时一起刷新。
- 最近活动：`mcp_activity` 在 /mcp 鉴权通过时记内存时间（不写盘）；网页授权再用最近一次签发访问令牌的时间（到期 − 900 秒）兜底。

## 出现的问题
- 第一版收起「签发」表单时，内容在 `Collapse` 收起前就卸载了，高度直接跳 0（验收测到 0,0,0）。表单和令牌框改为一直挂着（收起时 inert），用 key 在每次打开时重置；令牌在收起后再清掉。
- 列表标题原来带 `role=status`，读屏不再当标题；改成 `aria-live`。
- 撤销按钮的红色被 `.quiet` 的颜色盖掉，提高选择器优先级。
- 设置流程变长后，副本更正验收的「保存只发一个请求」断言撞上引擎状态 / 数字实体的 8 秒轮询（之前是碰巧没撞上）；断言改为忽略这两个轮询接口。
- 原验收用 WAAPI 高度动画取样，`Collapse` 是 `grid-template-rows` 过渡；取样函数两种都认。

## 可能带来的新问题
- 手工令牌的最近活动只在内存，服务重启后显示「暂无记录」直到下一次调用。
- 改权限只对手工令牌；网页授权要改权限需客户端重新申请。
- 已验证：`python3 tools/run_tests.py`（741）、`npm --prefix web test`（269）、typecheck、build、`check_docs`、`tools/browser_acceptance.sh`；390px 深 / 浅色截图：列表、两个连接展开、改权限表单与「确认撤销」。

## 过渡检查
- 行展开、连接详情、改权限表单、签发表单、令牌框：`Collapse`（高度 + 透明度），箭头旋转。
- 新连接挂载后下一帧展开；撤销成功先收起该行（320ms）再换数据。
- `Seg` 切换滑块滑动，代码框文字替换不改容器结构。
- 减少动态效果：全局关闭过渡，验收确认签发表单展开无动画。
