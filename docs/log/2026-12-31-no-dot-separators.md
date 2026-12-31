# 2026-12-31 · 界面不再用点作分隔符

- **作者**：Claude
- **范围**：网页与 iOS 全部界面文字、导出清单、对应测试

## 改了什么

- 网页和 iOS 里拼接用的点分隔一律改为全角空格；版本信息行去掉点，靠间距分开。
- 运费方式的值（如「国际小包 · 航空」）已存进账本，值不改，只改显示。

## 出现的问题

- 用户以前要求过不用点，之后的改动又陆续加回，最近一次还给版本信息行加了分隔点。

## 怎么解决的

- 全仓扫一遍后批量替换，单元测试、网页验收和 `contracts/copy-history.json` 的期望一起改；规则写进定案。
- 网页通知按分隔符拆两段时偏移量写死为 3，换成一个字符后会吞掉两个字，已改为 1。
- 补跑网页单元测试时发现委托改动的两处问题：切换条样式没用统一的手机断点（已改），两条测试期望过时（已更新）。

## 可能带来的新问题

- 没有机械检查，以后仍可能有人写回点分隔。
- 审批摘要里的专辑行和 MCP 选项卡与卡片（server/mcp_ui）已改；服务端的活动记录、MCP 回执、导出前已排队的旧请求标题、官网和开发工具未改。
- 窄屏上全角空格比点略宽，个别行可能提前换行。

## 过渡检查

- 无容器变化：只换分隔字符与间距。

## 三端检查

- 网页与安卓：同一份网页代码，已改；安卓要等正式版下发，未单独验证。
- iOS：已改；对照表两端同批处理。
- 只改了一边的对照文件，逐个查过另一边没有点分隔，不用跟改：`McpMark.tsx`、`McpScopes.tsx`、`moduleIcons.tsx`、`useArtExpand.ts`、`HistoryPage.tsx`、`CopyCard.tsx`、`PurchaseForm.tsx`、`LookupCard.tsx`、`Lightbox.tsx`、`Cards.css`、`PackagingIcon.tsx`、`OrderAlbum.swift`、`ArtistWorkRow.swift`、`ArtistSourcePanel.swift`、`ArtistCandidates.swift`、`ReserveTag.swift`、`CopyTracklist.swift`、`BatchOrderSection.swift`、`CopyDetailView.swift`、`ShipmentLabelView.swift`、`AddRecordView.swift`、`ReserveSheet.swift`、`ReserveCatalogSearch.swift`、`LookupArtistWorks.swift`、`ShipmentForms.swift`、`CopyManagePage.swift`、`CopyPurchaseDetails.swift`、`EntryCoverPanel.swift`、`ShipmentFields.swift`、`PurchaseDraftsView.swift`、`InventoryRows.swift`、`TrashView.swift`、`ShelfSummaryRows.swift`、`ShipmentCardView.swift`。
- `Toast.tsx` 不用改：拆分逻辑在 `core/notice.ts`，已改。`App.tsx` 不用改：`LedgerTabs.swift` 改的是灵动岛，网页没有。`ReserveArtRow.tsx` 不用改：网页的单张毛利在委托卡片里。
