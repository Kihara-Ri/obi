# 2026-12-22 · 批量保存文案，精简预览和资料包

- **作者**：Claude
- **范围**：`server/copy_writes.py`（新）、`preview_diff.py`（新）、`mcp_workflows.py`、`mcp_editions.py`、`operation_checks.py`、`listing_agent.py`、`review_summary.py`、`mcp_library.py`、`mcp_trading.py`、`mcp_ui/choices.js`

## 改了什么

- `save_listing_copy` 的 input 可只给 items（1–20 份）。整批同一事务，原来的单份写法不变。
- 保存预览不再重复正文，改给 targets 和 replaces（会被覆盖的旧标题）。
- `update_edition` 预览只列有变化的字段，曲目只给数量，不再附历史依据。
- `get_listing_package` 去掉与 photoOrder 重复的 photos。有分碟曲目时去掉平铺的 tracklist。

## 出现的问题

保存一份文案要预览和提交两次调用，正文在预览里出现三遍。资料包的曲目和照片顺序各列两遍。

## 怎么解决的

- 文案写入移到 `copy_writes.py`，单份和批量走同一条路。一批里有问题的副本一次列全。
- 只精简返回给 Agent 的内容。本人审批、ZIP 清单和 HTTP 接口仍是完整内容。
- 曲目没有从 `public_context` 里删。它参与文案指纹，删掉会让所有已存文案被误标待复核。
- 新增 `test_mcp_copy_batch.py`，覆盖整批保存、过期、无效参数、审批全文、资料包和核版差异。卡片验收加了批量文案。

## 可能带来的新问题

- 依赖预览 `after`、`evidence` 或资料包 `photos` 的外部脚本需改用 input 和 photoOrder。
- 一批里一份过期会挡住其他份，属有意为之。
- 核对曲目要另查 get_edition。

## 过渡检查

确认卡片只多了内容行，沿用原有高度过渡，不新增容器。

## 三端检查

不改网页、iOS、安卓界面。审批内容仍是纯文本，批量时逐份列出。

## 关联

D-069 · D-070 · 2026-12-22-mcp-listing-flow.md
