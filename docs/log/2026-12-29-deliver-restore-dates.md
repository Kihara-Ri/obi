# 2026-12-29 · 库存直接交付、回收站批量恢复、管理页卡片化与日期写法

- **作者**：Claude
- **范围**：网页 `core/{format,reservations,release-fields,rates,sale-progress}.ts`、`forms/SaleForm.tsx`、`forms/DetailDrawer.*`、`forms/detail/`（新增 `DetailSection.tsx`、`PurchaseSection.tsx`）、`pages/{BulkBar,ShelfPage,ShipmentCard}.*`、`components/Cards.tsx`、`styles/{components,shelf,shipments}.css`；iOS 对应文件与 `ObiKit`（新增 `ObiCore/LedgerDate.swift`、`ObiFlow/InventoryRecordFlow.swift`）；浏览器验收 `reserve-deliver-acceptance.mjs`（新）

## 改了什么

- 国内库存多选含已预定的副本时，主按钮是「交付 N 张」，按客户分开；没预定的另列「售出 N 张」。详情页的「记录售出」对已预定的副本同样变成交付。
- 交付表单自动列出并勾上选了「一起发给」这位客户的待发单，一起发出，运费按张数平摊。
- 回收站可多选、全选、批量恢复。
- 管理页、发行资料页改成图标卡片；日期统一写「12月15日」；签收标签不折行。

## 出现的问题

- 已预定的副本在库存里只有「不能上架」的限制，没有交付入口，只能去「找专辑」逐位客户点。
- 网页回收站在任何宽度都没有多选，批量移入后只能逐张恢复。
- 日期各处自己拼：`2026-12-15`、`12-15`、`2026.12.15` 混用。iOS 包裹卡片头部是一行不换行的 `HStack`，放不下时把标签压窄，「已签收 2026-12-28」折成两行、批次号被截断。网页头部本来就会整枚换行，没有这个问题。
- 上架验收和商品入口验收按旧的「状态 / 平台 / 链接」三行断言，改版后失败。
- 首次推送后 CI 的 Swift 测试失败：iOS 尾款日按系统日期判断要不要带年份，没有用列表传入的「今天」。本机其实同样失败，但过滤输出时没认出 Swift 的失败符号，误当成通过；之后以命令退出码为准。
- 新的交付验收单独跑能过，整套跑时前面的验收已把样本副本关联给别的委托，因而失败。

## 怎么解决的

- 分组规则放在 `core/reservations.ts` 的 `splitByCustomer` / `deliveryFor`，iOS 在 `InventoryRecordFlow.swift`，交付沿用原有售出表单和服务端接口，服务端没有改。
- 日期只有一处写法：网页 `dayText` / `momentText`，iOS `LedgerDate`，两端测试用同一组例子。
- iOS 头部改用 `TagLines`，标签各自单行，放不下时整枚换到下一行；网页的 `.pill` 也明确不收缩、不换行，写法一致。
- 两个旧验收改按「上架」卡片断言；交付验收跳过已关联的副本。
- 没有选：把导出的 CSV / PDF 也改成中文日期。那里要给表格软件读，保持原格式。

## 可能带来的新问题

- 界面上已预定的副本不能再当普通售出，要先在委托里选「不是这张」解除关联；服务端和 MCP 没有加这条限制。
- 找专辑里客户卡片的「交付 N 张」仍包含还在海外的副本，库存多选只给国内的。
- 展示封底的日期戳保留点号写法，是图案的一部分。

## 过渡检查

- 批量条的按钮随选择增减时，留下的从原位置和宽度滑到新的，新出现的淡入（新增 `pages/useActionFlip.ts`，iOS `InventoryBulkBar.swift` 用 `ledgerAnimation`）；回收站进出多选沿用库存的勾选列展开，恢复后行收起。
- iOS 回收站的勾选列宽度、单张「恢复」按钮和底部操作条都带过渡，减少动态效果时直接切换。
- 管理页卡片没有新的展开收起；数据变化后的重排沿用抽屉内容更新，iOS 分组用 `entryTransition`。
- 日期、标签只是文字变化，不涉及容器动画。

## 三端检查

- 网页：手机尺寸亮、暗两色截图核对了管理页、在途、售出中、回收站和交付表单。
- iOS：对应文件已同步，模拟器核对了详情、管理、在途、回收站批量恢复和交付表单。`pages/ShelfPage.tsx`、`pages/ShelfResults.tsx` 对应 `TrashView.swift` 与 `InventoryView.swift`；`DetailSection.tsx` 对应 `ObiDetailPage.swift` 的 `ObiSection`，`PurchaseSection.tsx` 对应 `CopyPurchaseDetails.swift`。
- 只改日期写法、另一边在别的文件里改：`McpSettings/{Activity,scopes}.ts*` 对应 `MCPConnectionRow.swift`、`MCPAccess.swift`，`McpConnection.tsx`、`McpMark.tsx`、`McpScopes.tsx` 不自己拼日期，不用改；`ArtistWorkItem.tsx`、`ReserveArtistWorks.tsx` 对应 `ArtistPresentation.swift`、`ReservePresentation.swift`，`ArtistWorkRow.swift`、`LookupArtistWorks.swift` 只显示它们给的文字。
- `DetailDrawer.tsx` 的摘要行对应 `CopySummaryRows.swift` 与 `CopyEditToolbar.swift`，`CopyDetailView.swift` 只负责拼装；`SaleCard.tsx` 对应 `SaleReadModel.swift`，`SaleCard.swift` 不用改；`ShipmentCard.tsx` 对应 `ShipmentCardContent.swift`（标签单行、日期），`ShipmentCardView.swift`、`ShipmentCosts.tsx` 不用改。
- `Cards.tsx` 只是放开回收站的勾选，iOS 在 `TrashView.swift` 里做，`ShelfCardGrid.swift` 不用改。`Rows.tsx` 只剩行列表，外观没变；卡片在 `DetailSection.tsx`。
- 安卓：随网页走，等下一次正式版下发（D-022/D-023）。

## 关联

D-015 · D-063 · D-065 · D-075
