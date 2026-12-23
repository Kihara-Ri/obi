# 2026-12-23 · iOS 字号与行距统一到网页手机版

- **作者**：Claude
- **范围**：`ios/Obi/` 全部界面的字号、列表与表单行距

## 改了什么

- 约 240 处系统字号换成 `ObiType`，根视图默认 14，没写字号的文字也跟着变。
- 新增 `Components/ObiList.swift`：`ObiList` 和 `ObiForm` 统一行距，行高下限 40。
- `ObiType.swift` 新增分组标题、下拉行和日期胶囊的共用写法。
- 更正面板和买入面板的高度随内容减小。
- 规则写入 D-072。

## 出现的问题

- 分组标题、下拉选项和日期胶囊不跟随外层字号，仍是系统的大字。
- 下拉选项换写法后变成蓝色。
- 找专辑顶栏的「更多」「添加」比其他页小一号。
- 编辑专辑最上面多出一条通到右边的线。

## 怎么解决的

- 分组标题单独设字号。下拉选项和日期胶囊下调三档系统字号，标题另放一侧。
- 下拉选项恢复灰色，找专辑顶栏与其他页取同样字号，隐藏首个分组的上边线。
- 模拟器用离线样本看过库存、在途、更多、设置、交易记录、找专辑、查询、详情、管理、编辑专辑、买入信息、记录售出和编辑包裹。大字号看了在途的包裹表单和管理页。
- ObiKit 与 ObiTests 全部通过。没有新增测试，字号数值已有断言。

## 可能带来的新问题

- 分段控件由系统画，大字号下不放大，改动前就是这样。
- 没有逐页看过艺人页、登录、批量上架、委托表单、回收站和待处理，也没有在真机上看。

## 过渡检查

- 只改字号、行距和两块面板的高度，原有的 `entryTransition()`、`ledgerAnimation(value:)` 和 `contentTransition` 都保留。
- 面板进出仍是系统 sheet 动画。

## 三端检查

- iOS：改动如上。
- 网页：是这次的基准，字号和行距不用改。对照表里只改了 iOS 一侧的网页文件：`Activity.tsx`、`AlbumSummary.tsx`、`BulkBar.tsx`、`Cards.tsx`、`DetailDrawer.tsx`、`Drawer.css`、`ExchangeInput.tsx`、`ExportListForm.tsx`、`FlowSection.tsx`、`Lightbox.tsx`、`ManagePage.tsx`、`McpConnection.tsx`、`McpConnectionList.tsx`、`McpIssueForm.tsx`、`McpScopes.tsx`、`McpSettings.tsx`、`PurchaseForm.tsx`、`RecordCorrectionForm.tsx`、`ReserveAlbums.tsx`、`ReserveArtRow.tsx`、`ReserveDeposit.tsx`、`ReserveItemHead.tsx`、`Rows.tsx`、`SaleCard.tsx`、`Seg.tsx`、`ShelfListedSeg.tsx`、`ShelfSummary.tsx`、`ShipmentCard.tsx`、`TransitPage.tsx`、`shipShared.tsx`、`useArtExpand.ts`。
- 安卓随网页走，不需要发版。

## 关联

D-072 · D-071 · D-066
