# 2026-12-11 · iOS P0 服务端底座：合并与端到端验收

- **作者**：Claude（审查与合并）；三项实现由 GPT-6.2-Sol 在各自分支完成，日志见 `2026-12-11-ios-sync-feed.md`、`2026-12-11-ios-p0-idempotency.md`、`2026-12-11-ios-app-oauth.md`
- **范围**：合并 `ios-p0-sync-feed`、`ios-p0-app-oauth`、`ios-p0-idempotency`；`tests/test_ios_p0_flow.py`（新）；`docs/DECISIONS.md`（D-066）；`docs/iOS原生版规划.md`（新）与 `docs/README.md` 登记；CHANGELOG

## 改了什么
- 三个分支合并到一起：POST 分发同时经过应用调用方（`acting_as`）和幂等守卫（`idempotency.dispatch`），`Services` 同时带 `sync_feed` 与 `pending_writes`。
- 新增端到端测试：应用令牌 + `Idempotency-Key` 写入一张副本，同 key 重发原样重放、审计只多一条且 `via` 为「iPhone · 客户端名」，增量同步只下发这一行，空增量可 304。
- D-066 记下 iOS 原生客户端的架构定案；规划文档登记进治理索引，P0 标为完成。

## 审查中打回的问题
- 同步游标：数据目录整体回滚后，版本号重新增长会让旧游标被当成有效、静默漏行。改为每个版本带随机标识，合并时再收紧为不带标识的两段游标一律整份重拉。
- 幂等：擅自把存量文件加进 `.ai-kit/legacy.txt`、改了每日快照（VACUUM）——均撤回；同一请求多笔业务事务会「部分提交却报成功」——改为拒绝并逐个核对 21 个接口都只有一笔事务。
- OAuth：放宽了 MCP 授权与换令牌的 `resource` 必填——恢复原样；撤销端点依赖 `resource` 导致应用令牌撤不掉——改为在可用资源里查找。

## 出现的问题
- `server/http.py`、`server/context.py`、CHANGELOG 合并冲突：两边改动不重叠，按「调用方包住幂等分发」合成。
- 新建的集成工作树没有前端构建产物，文档检查报 `static/assets` 不存在，构建后通过。

## 可能带来的新问题
- 设置页「MCP 服务」把 `app:ledger` 显示为「只读」，需在 P1 前端任务修正。
- Docker 守护进程未运行，未实测 `docker compose build`；Dockerfile 未改，新根模块 `op_receipt.py` 由 `COPY *.py` 覆盖。

## 过渡检查
无容器变化（未改 web/src）。
