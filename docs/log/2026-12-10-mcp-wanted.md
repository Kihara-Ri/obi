# 2026-12-10 · 帮我找专辑：委托工具与对话选项卡片（MCP Apps）

- **作者**：Claude
- **范围**：`server/wanted.py`（新）、`server/mcp_wanted.py`（新）、`server/mcp_apps.py`（新）、`server/mcp_ui/card.html|css|js`（新）、`server/mcp_server.py`（resources、说明）、`mcp_tools.py`（`meta`、`_meta`）、`mcp_errors.py`（`ToolError` 移入、`needs_choice`）、`mcp_prompts.py`（`find_album`）、`mcp_purchase.py` / `purchase_drafts.py`（`wantedItemId`、`wantedFor`）、`oauth_protocol.py`、`client_scope_storage.py`、`domain_reservations.py`（条目 `via`）、`storage.py`（草稿入账时标记找到）、`tools/package_app.py`（打包 `mcp_ui/`）；`web/src/core/reservations.ts`、`purchase-drafts.ts`、`pages/ReservationCard.tsx`、`WantedList.tsx`、`PurchaseDrafts.tsx`、`components/McpSettings/scopes.ts`；测试 `tests/test_wanted.py`（新）、`test_mcp.py`、`test_mcp_contract.py`；MCP接入、接口场景指南、对外令牌、使用说明、site api-mcp、CHANGELOG

## 改了什么
- 新权限 `reserve:read` / `reserve:write`，「找唱片」一组（含采购评估、记待确认买入）。工具 `list_wanted`、`choose_wanted_target`、`add_wanted`、`show_find`、`update_wanted_status`、`withdraw_wanted`（仅卡片可调）。写入全部经 `Store.change_reservations`，同一套校验、版本号和审计。
- `add_wanted` 必须给明确的目标，缺了返回 `needs_choice` 和可选项；同一处已有同名在找的专辑原样返回。
- MCP Apps：两个渲染工具带 `_meta.ui.resourceUri = ui://obi/wanted-card.html`，服务端新增 `resources/list|read`。卡片（原生 JS，不加载外部资源）显示「这张算谁的」「确认找到的货」，点选后调用工具写入，并用 `ui/update-model-context` + `ui/message` 把选择告诉模型；结果页可撤销。
- 待确认买入可带 `wantedItemId`：记草稿时校验条目、记下 `wantedFor`；入账时（`Store.save` 同一事务）那条若还在待找，记为已找到并关联新副本。
- 委托条目新增 `via`（经哪个 Agent 加入），委托页说明行写「经 ChatGPT」；草稿行写「为小林找的」。

## 出现的问题
- `mcp_tools.py` 已接近 200 行，`ToolError` 在 `mcp_tools` 里，新模块 import 会循环。
- 旧测试断言 `resources/list` 返回 -32601、能力只有 tools / prompts。
- 打包清单只收 `server/**/*.py`，卡片的 html / css / js 进不了发布包。

## 怎么解决的
- 委托工具放在 `mcp_wanted.py`，`ToolError` 移到 `mcp_errors`。
- 测试改为：没有 `reserve:write` 时 `resources/list` 返回空列表，用 `resources/subscribe` 验证未知方法。
- `package_app.manifest` 加 `server/mcp_ui/*.*`；Dockerfile 本来就整目录复制 `server/`。

## 可能带来的新问题
- 客户称呼会经卡片和工具结果进入 ChatGPT / Claude 的对话（用户已确认接受）。
- 卡片能否显示取决于客户端对 MCP Apps 的支持；不支持时退回编号选项，`ui/message` 不被支持时只更新模型上下文。
- 「加到最近的委托」不让用户再选具体哪一次委托；要加到更早的委托，可在 Obi 里移动或让 Agent 用 `add_wanted` 指定 `orderId`。
- 草稿入账自动标记找到时不校验副本状态（新副本总是在库），委托页随状态轮询刷新。

## 过渡检查
- 卡片每次切换视图（选项 → 已加入 → 已撤销；确认 → 已记草稿 / 已标记）整块淡入上移 280ms；勾号弹出 340ms。
- 「新客户」输入行用 `grid-template-rows` 0fr→1fr 展开 / 收起 260ms，不是直接出现。
- 按钮按下缩放、悬停描边、提交中整块半透明都有过渡；尊重 `prefers-reduced-motion`。
- Obi 网页侧只在已有说明行里多一段文字（委托条目「经 ChatGPT」、草稿「为小林找的」），没有新容器或容器尺寸变化。
