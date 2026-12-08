# 2026-12-08 · 专辑录入流程统一 + 必填前后端同一口径

- **作者**：Claude
- **范围**：`server/record_requirements.py`、`server/routes.py`；`web/src/core/release-flow.ts`、`core/record-requirements.ts`、`core/regions.ts`；`components/NeedChips/`、`LookupProgress`、`CopyEditionFields`、`ReleaseMetadataFields`；`forms/RecordForm.tsx`、`PurchaseForm.tsx`、`focusNeed.ts`、`form-feedback.css`、`forms/record/`（`useReleaseLookup`、`ReleaseLookupSection`、`CopyCard`、`useOffline`、`pickRelease`、`IndistinctOffer`、`ReleaseDetails`）；`ui/Drawer.css`；测试与文档

## 改了什么
发行版检索改成显式状态机（未查询 / 查询中 / 选版本 / 查不到 / 已绑定 / 手动录入），必须先查，自动重试两次，连续两次没结果才给手动录入。手动录入与已绑定版本都在「这一张」一张卡里逐项确认。必填规则写成一份（服务端 + 前端镜像），底栏「还差 N 项」列出缺项，服务端拒收缺项。见 D-064。

## 出现的问题
- 用户截图：查不到时状态文字被挤成竖排；「Discogs：Discogs 暂时不可用 暂不可用」重复；手动录入不知道往哪填；漏填金额 / 地区仍能保存。
- 写服务端测试时，未绑定记录的 `country` 会被 `prepare_release_update` 转成 `countryOverride`，「待核对要自己的地区」的用例最初没触发；`regionCandidates` 需要绑定才能保存。改成不带 `country` 测，并直接测 `copy_region`。
- `NeedChips` 起初放在 `components/ui/`，但它引用 `core/flip`，违反 ui 单元自包含，挪到 `components/NeedChips/`。

## 怎么解决的
- 根因是状态散在 typed / mode 双轨、多个布尔量和清错误的 useEffect 里。改为 `flowStep` reducer + `flowPhase` 推导，界面只读推导结果；被删掉的：常驻「先记录」、非官方复选框、手动模式的「手动更正发行资料」、重试草稿编辑器、160ms 离场定时器、区块里的 useLatched 补丁、字段错误的清除副作用、`footer-hint`。
- 状态卡改成两行（文字 `flex:1 1 auto` 占满剩余宽度，按钮另起一行），竖排问题从结构上消失；`failedSources` 原因已带来源名时不再重复加前缀。
- 必填：`check_save` 在 `api_records` 里逐条检查；前端 `newRecordNeeds` / `metadataNeeds` / `purchaseNeeds` 同口径。侧标默认值由 `copyObi` 纯函数算（已知非日本地区 → 无侧标），保存时提交实际生效的值，没有副作用。
- 放弃的方案：保存时逐个弹字段错误（旧做法，一次只看到一个缺项，且要靠副作用清除）；只做前端校验（旧数据和其他客户端照样能写进缺项）。

## 可能带来的新问题
- 旧记录如果缺地区 / 包装 / 侧标 / 发行版类型，编辑资料时必须先补齐才能保存（用户要求的最严口径）；「记不清金额 / 日期」逃生口用户未定，暂不提供。
- 「查不到」与「暂时不可用」都计入两次门槛（与方案原文略有出入：方案只说查不到），资料库长时间宕机时两次重试失败后也能手动录入。
- 已验证：`python3 tools/run_tests.py`、`npm --prefix web test`、typecheck、build、浏览器验收；见本次会话。

## 过渡检查
- 进度卡出现 / 收起、状态卡、状态卡第二行按钮、候选列表、同版多地区入口、已确认摘要、查询介质筛选：全部在 `Collapse` 里，高度 0fr ↔ 1fr + 淡入淡出（`--dur-slow` / `--dur`）。
- 状态文字换一句：`key` 随状态变，`lookup-in` 淡入上移（`--dur`）；重试时进度卡标题 `lp-title` 淡入、进度条按 `retry` 重播。
- 「这一张」整块及其中的类型 / 介质 / 地区 / 版本说明各项：`Collapse`；侧标提示换句：`copy-hint` 淡入。
- 「还差 N 项」：新胶囊 `need-in` 缩放淡入；补上的胶囊 `.is-leaving` 缩小淡出（`--dur`）后移除，其余 `playFlip` 平移补位；数字 `need-count` 换新；全齐整行 `Collapse` 收起，收起时保留最后的数字不跳 0。
- 保存按钮灰 ↔ 主色：基础按钮已有 background / border-color / color 的 `--dur` 过渡。
- 减少动态效果：胶囊与数字只留 `need-fade` 淡入，离场不缩放；FLIP 由 `playFlip` 自行跳过；点胶囊跳转用瞬时滚动。
