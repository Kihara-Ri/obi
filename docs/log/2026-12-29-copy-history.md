# 2026-12-29 · 流转记录，收货后也能退款退货

- **作者**：Claude
- **范围**：服务器 `domain_copy_moves.py`（新）、`storage.py`、`server/mcp/{mcp_ledger_reads,mcp_library}.py`；网页 `core/{copy-history,ledger,sale-progress}.ts`、`components/HistoryTimeline/`（新）、`forms/detail/HistoryPage.tsx`（新）、`forms/{ConfirmForm,SaleForm,SaleProgressRows,DetailDrawer}.tsx`、`forms/detail/ManagePage.tsx`、`pages/{SaleCard,ShipmentDrawer,TradesPage,LedgerChart,LedgerTable,MorePage}.tsx`；iOS `ObiTrade/CopyHistory.swift`（新）、`ObiLocal/LocalMoves.swift`（新）、`Detail/CopyHistoryPage.swift`（新）及交易、统计对应文件；`contracts/copy-history.json`（新）

## 改了什么

- 专辑详情多了「流转记录」：买入、海外发出、到国内、售出、发货、收货、退款或退货按日期排成一条线，撤销过的收在底部。详情那一行直接写最近一步。
- 已确认收货的交易可以登记「退货 · 专辑寄回」或「仅退款 · 买家留着」，也能撤销。
- 记录售出时选「已发货」，把售出日记为发货日。
- 管理页去掉「运输」「交易历史」两张卡片，详情去掉「运回 / 在途」一行。

## 出现的问题

- 包裹、交易、管理三处各有一段日期，没有一处能看完一张专辑的经过；退回后再卖的专辑更看不清。
- 撤销退款、撤销签收会把日期从单据上清掉，手动调库和移入回收站也不在单据上。
- 收货后买家要退，只能去改费用，账和库存都对不上。
- iPhone 断开服务器时只带走最近一百条操作记录，照服务器的算法重算会丢步骤。

## 怎么解决的

- 步骤全部由现有单据推出，不新建流水；单据上没有的从操作记录取，见 D-078。两端用同一份 `contracts/copy-history.json` 核对。
- 退款后的到账月份保持原样，差额记在退款月份，服务器给出退款前的到手与利润。
- iPhone 离线账本存下服务器带来的步骤和最后一条操作编号，只往后追加；离线恢复也能撤销之前的「移入回收站」。
- `types.ts` 加字段后超过 200 行，备份的两个类型移到 `core/backup-types.ts`，由原文件转出，引用处不变。

## 可能带来的新问题

- 早于操作记录的手动调库补不出来。
- 旧交易没有发货日，流转记录里显示「售出并发出」，不猜日期。
- 只有退款、没有售出的月份，到手和利润会是负数，这是该月的真实变化。
- 地址不再出现在管理页，点流转记录里的售出步骤看那笔交易。

## 过渡检查

- 时间线：撤销步骤的展开收起，网页走 `Collapse`，iOS 用 `withAnimation` 加 `entryTransition`；步骤增减、金额变化时卡片高度平滑，减少动态效果时直接切换。
- 详情入口行的文字变化淡入。流转记录、包裹、交易之间沿用抽屉下钻和系统推入。
- 退款表单：切换场景时寄回运费一行的增减沿用原有过渡，说明文字变长时 iOS 用 `ledgerAnimation`，网页沿用抽屉内容更新。
- 管理页和详情只是少了固定的卡片和一行，没有新的切换。

## 三端检查

- 网页：手机尺寸截图核对了详情、流转记录、运输批次、交易记录和收货后的退款表单。
- iOS：模拟器核对了同样几页和撤销步骤的展开。`HistoryPage.tsx`、`HistoryTimeline.tsx` 对应 `CopyHistoryPage.swift`；`DetailDrawer.tsx` 对应 `CopyDetailView.swift`；`ManagePage.tsx` 对应 `CopyManagePage.swift`；`ConfirmForm.tsx` 对应 `SaleConfirmationSheet.swift` 和 `TradePresentation.swift`；`SaleCard.tsx` 对应 `SaleCard.swift`。
- 只改一边：`SaleForm.tsx`、`SaleProgressRows.tsx` 的发货日在 iOS 由 `SalePayload.swift` 写入，`SaleSheet.swift`、`SaleProgressRows.swift` 不用改；`ShipmentDrawer.tsx` 只改返回文字，iOS `ShipmentDetailView` 用系统返回钮；`LedgerTable.tsx`、`LedgerChart.tsx` 对应 `LedgerStatistics.swift` 和 `LedgerMoneyCharts.swift`；`TradesPage.tsx` 对应 `TradeLedger.swift`，`MorePage.tsx`、`AppNav.tsx`、`PageHead.tsx` 对应 `MoreShell.swift`。
- 对照表里另外四处不用改另一边：`AppNav.tsx` 的交易数在 iOS 由 `MoreShell.swift` 计算，`MobileDock.swift` 不显示这个数；`PageHead.tsx` 改的是桌面侧栏的账本概览，`ShelfHeader.swift` 没有这块；`icons.tsx` 新增的图标在 iOS 走 `WebIcon.swift`，`ObiIcon.swift` 不用改；`RollbackSaleView.swift` 只改了注释，`SaleDrawer.tsx` 不用改。
- 安卓：随网页走，等下一次正式版下发（D-022/D-023）。

## 关联

D-015 · D-074 · D-075 · D-078
