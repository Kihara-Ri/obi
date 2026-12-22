# 2026-12-22 · Agent 操作与界面一致

## 改了什么

- 完整管理的连接免逐次允许，预览后直接提交，`edit_wanted` 一次写入（D-070）。
- 新增 `manage_copies`、`manage_purchase`、`list_purchase_drafts` 和权限 `stock:write`。`manage_shipment` 增加撤销签收、取消。`manage_sale` 增加取消、撤销退款、补填寄回运费。`record_purchases` 可带 `purchaseDraft`。
- `update_edition` 用编辑表单的必填校验。保存后处理抽到 `server/record_followup.py`，网页与 MCP 共用。
- `mcp_workflows.py` 中的包裹、销售、客户命令拆到 `mcp_transactions.py`。
- 新增 `start_photo_upload`、`manage_copy_details`、`get_collection_settings`、`get_artist`、`list_twins`、`manage_collection` 和权限 `library:write`。`manage_customer` 可修改和删除客户、委托与条目，命令移到 `mcp_customers.py`。
- 新增 `POST /api/mcp/photo`，凭 10 分钟有效的地址写暂存区。`routes.UPLOAD` 每项增加鉴权方式。
- `tests/test_agent_parity.py` 核对每个人工写接口是否有工具。

## 出现的问题

对照发现界面里的撤销和日常维护大多没有工具。Agent 核版能存下缺项资料，记买入后不找店铺图标。

## 怎么解决的

- 工具只把请求换成 `storage.py` 已有的命令，状态与金额规则没有第二份。
- 直接提交只看权限是否齐全，不另设开关。计划仍绑定连接与权限，提交时复核版本。
- 艺人编号和作品归属在预览时联网核对，提交时只写库，避免持有写锁时联网。查候选不会自动绑定，与界面的自动采用分开。
- 客户与委托的预览先在副本上试算，已交付不能删等限制提前报出。
- 改金额、币种或日期时清空实际支出，与买入表单相同。

## 可能带来的新问题

- 缺必填项的旧副本，Agent 须先补齐才能改单个字段。
- 已有连接没有 `stock:write` 和 `library:write`，补齐前不算完整管理。
- 闲鱼订单现在可由 `manage_sale` 取消或退款，收货与到账仍走专用工具。
- 尚未在真实客户端试用。不能发 HTTP 请求的客户端无法上传本地照片。
- 删除照片、客户和委托无法撤销，完整管理的连接也不再逐次确认，只靠预览和操作记录。

## 过渡检查

没有容器变化。对话卡片只增加操作名称。

## 三端检查

网页与 iOS 界面代码未改。等级说明和权限名称由服务端下发，两端自动更新。

## 关联

D-058 · D-068 · D-069 · D-070 · 2026-12-17-operation-activity.md
