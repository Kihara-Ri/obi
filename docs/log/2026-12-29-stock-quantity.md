# 2026-12-29 · 同款库存数量
- **作者**：Dot
- **范围**：Web/iOS 新增批量采购、库存列表及网格，后端可选 stockLot 标识。
## 改了什么
手动核版只做一次，按数量增加同款实物；待确认草稿相同渠道、日期、单价、目录线索和品相的候选，必须由用户确认实际一致才可合并。每张都有独立账本 ID 和草稿 ID，费用按实物张数分摊。新增同款 UUID，旧资料不自动合并。库存默认合并未分别修改、上架、运输、预定的同款组，显示实际库存数；多选展开逐张处理，销售、运输及成本流水仍按实物。
## 出现的问题
此前同款必须重复核版，并在库存以多个相似卡片出现。
## 怎么解决的
共同资料复制但不复制实物照片，照片绑定索引同步清理。浏览器真实手机验收：两个相同的待确认草稿只核对一次，消费两个准确 ID，费用与尾差准确，库存显示 ×2，多选展开两条。
## 过渡检查
数量变动使用现有金额区、按钮和 iOS 数字动画；库存切换选择复用现有列表 FLIP 与 iOS entryTransition，数量标签随实物状态更新，不改顶栏与底栏结构。共同费用总额、待确认队列及已核对数量随行变化保持一致；减少动态效果遵循既有组件。
## 三端检查
BatchPurchaseForm.tsx 对应 BatchPurchaseView.swift；ShelfResults.tsx 对应 InventoryResultRows.swift、ShelfRecordRow.swift、ShelfRecordCard.swift；Cards.tsx 对应 ShelfCardGrid.swift（其既有封面布局不变，数量标签在 ShelfRecordCard 与 ShelfRecordRow）；ShelfPage.tsx 对应 Browsing/InventoryView.swift（原入口不变，仅下层展示由 InventoryResultRows 负责）。InventoryRows.swift 不改：队列/回执仍生成逐张记录，显示时才由 InventoryResultRows 折叠。TrashView.swift 不改：回收站始终逐张显示，不合并。Android 跟随网页，正式版更新外壳。
## 可能带来的新问题
曾经各自录入的同名独立副本不自动推断成同款，用户可继续逐张操作。进入选择模式仍显示每张实物，避免批量结算时遗漏；某张单独操作后原组数量减少。
