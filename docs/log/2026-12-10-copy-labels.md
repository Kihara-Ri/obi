# 2026-12-10 · 运输批次编号与标签

- **作者**：Claude
- **范围**：`domain.py`（`batch_code`、`copy_label`、`label_order`，`clean_record` 丢弃 `label`）、`storage.py`（`ship` / `update_shipment` / `shipment_action cancel` / `to_overseas` 与撤销）；`server/agent_reads.py`、`copy_search.py`、`mcp_schemas.py`、`mcp_tools.py`；`web/src/core/label-sheet.ts`（新）、`forms/LabelSheetForm.tsx` + `.css`（新）、`pages/ShipmentCard.tsx`、`components/AlbumSummary.tsx`、`forms/detail/ManagePage.tsx`、`core/search.ts`、`core/album-types.ts`、`types.ts`、`styles/album-summary.css`、`styles/shipments.css`；测试 `tests/test_copy_labels.py`（新）、`tests/test_sample_library.py`、`web/tests/copy-label-search.test.mjs`（新）；D-065、界面与功能定案、使用说明、MCP接入、REGISTRY、CHANGELOG

## 改了什么
用户：唱片运回国内后不是自己管，要按到货批次放在一起，批次用时间标记，再加每张的编号；贴小标签在包装上，发货时找，找到撕掉；旧的不用管。
- 编号 = 打包发货日 YYMMDD（同日第二批起 B、C…，跳过 I、O）+ `-` + 批内两位序号。「打包运输」时生成；批内按艺人、专辑名排序（包裹 `items` 也按这个顺序存，卡片顺序与标签一致）。包裹存 `batch` 与 `nextLabel`，副本存 `label`。
- 只增不减：移出 / 撤销 / 调回海外去掉编号、号码作废；调回海外的撤销恢复编号；改发货日期不改批次号；旧包裹（无 `batch`）加专辑不编号；编辑表单与新建都不能写 `label`。
- 在途包裹卡片：「批次 261209」描边胶囊 +「标签」按钮 → 抽屉列出编号，生成 A4 不干胶 3 × 8 格 PDF（画布画页 + `jpegPagesToPdf`，每格大号编号、艺人、专辑名、浅色格线）。
- 副本摘要（库存、在途、售出中共用 `AlbumSummary`）元信息行最前加描边编号牌；管理页第一行「编号」。库存搜索：完整编号只认这一张（模糊容错会把同批 -01 带出来），只输批次号列出整批。MCP 副本基础字段加 `label`，`find_copies` 按文字也搜编号。

## 出现的问题
- 样本库两条断言按勾选顺序写死了包裹 `items` 的顺序和运费尾差落点，排序后改为按艺人顺序（尾差落在批内第一张 mbdtf）。
- 手机上在途卡片四个按钮折成两行，「打印标签」改成「标签」（读屏名仍是「打印标签」），手机按钮左右内边距收窄到 8px，一行放下。
- 浏览器验收时控制台有 Service Worker 脚本取不到的报错，是内置浏览器对本机地址注册 SW 的问题，`/sw.js` 本身 200，与本次无关。

## 验证
- `python3 tools/run_tests.py` 全过（新增 9 条编号测试）；`npm test` 271 过；typecheck、build 通过。
- 验收实例副本里用接口打包 4 张（2026-12-09）：批次 261209，按艺人编 01–04；手机尺寸看在途卡片（批次胶囊、按钮一行）、展开后每行编号牌、「标签」抽屉列表；生成 PDF（128 KB），截下画布确认版面；签收后库存搜「261209-03」只出 Synchronicity。
- 没验证：真机 iPhone 上分享面板打印 / 存 PDF，实际不干胶纸打印对位。

## 可能带来的新问题
- 6 位数字 + 2 位的搜索词（如某个 8 位数字）会被当成编号精确匹配，不再模糊搜备注。
- 不干胶纸规格不止 3 × 8；对不上时要加别的版式。

## 过渡检查
- 副本摘要元信息行：多了编号牌，信息行原本就在 `Collapse` 里，从无到有（如签收后才有编号不会发生——编号打包时就有）整行平滑展开；打开条件加了 `r.label`。
- 在途卡片头部：批次胶囊和「标签」按钮随卡片一起渲染，不单独出现 / 消失（有批次的包裹从创建起就有），无新增容器变化。
- 打印标签抽屉：沿用抽屉自身的进出场动画；内容一次给全，生成中只换按钮文字，生成完关闭抽屉，无其他容器变化。
- 管理页「编号」行：随页面一起渲染，无变化过程。
- 库存搜索结果：沿用列表原有的增删过渡。
