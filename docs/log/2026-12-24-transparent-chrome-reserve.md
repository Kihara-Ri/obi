# 2026-12-24 · 页头底栏透明、委托页层级与 iOS 切页

- **作者**：Claude
- **范围**：`ios/Obi/Components/`、`ios/Obi/Reserve/`、`ios/Obi/LedgerTabs.swift`、`ios/Obi/Browsing/`、`ios/Obi/Shelf/ShelfHeader.swift`、`ios/Obi/Lookup/LookupControls.swift`、`web/src/styles/layout.css`、`web/src/pages/BulkBar.css`、`web/src/pages/ReservationsPage.css`、`web/src/forms/ReserveStatus.*`

## 改了什么

- 页头和底栏后面不再铺底色。标题、返回、「已选 N 张」各垫一枚悬浮胶囊，状态栏后面留一段渐隐。查询页的搜索区整块改为悬浮面板。
- 委托条目的只读状态改为灰底小标签，绿色实心圆只留给能点的。定金加重，分隔线画在艺人之间。iOS 放大客户名，委托带进度条。
- iOS 同步提示从底栏上方移到页头上方（`SyncNotice.swift`）。
- iOS 切页状态经引用下传（`LedgerStage.swift`），二级页的凹陷和滑入拆到 `MoreShell.swift`。

## 出了什么问题

- 用户反馈委托页不清晰，同步提示在底部不明显，绿勾和「运输中」同色、看不出能不能点，页头和底栏的底不透，切页和打开二级页不流畅。
- 切页状态原先直接写进环境值，开始和结束时每个列表单元格都重新布局。
- 页面缩放时系统收回安全区以外的部分，内容在底栏上沿断开。

## 怎么解决的

- `ledgerSlot` 只传引用，由真正要动的那一层读取。`FullPage` 先铺满整屏、手动补回安全区，再做缩放。
- 透明后纯文字标题会和内容叠在一起，所以垫胶囊。没有选「滚动后才出现底色」，那样仍是一条不透的底。

模拟器优化构建，同一段脚本。测量时机器负载高，数值波动大，只看量级：

| 操作 | 改前 | 改后 |
| --- | --- | --- |
| 切底栏页面，累计停顿 | 181–212 ms | 60–105 ms |
| 切底栏页面，最长停顿 | — | 35–88 ms，另有一次 144 ms |
| 打开二级页，首帧 | 102–580 ms | 41–114 ms（加 `FullPage` 前） |
| 打开二级页，最长停顿 | — | 57–396 ms（加 `FullPage` 后，负载 57 以上） |

## 可能带来什么新问题

- 打开二级页的首帧仍可能有明显停顿，需在真机上确认。
- 新页面的页头如果放纯文字，要用 `headerLabel()`，否则会和内容叠在一起。
- 页头空隙拦住点按，从这里起手也不能滚动列表，与改前相同。
- 未测大字号、「减少动态效果」和真机。

## 过渡检查

- 同步提示进出：`entryTransition()` 加 `ledgerAnimation`，页面随之平滑下移。
- 页头：切页时两份原位交叉淡化，时长和曲线不变。「已选 N 张」的数字用 `numericText`。
- 委托行圆圈、进度条、灰标签：随 `ledgerAnimation` 变化。网页圆圈动画不变。
- 切页和二级页：时长和曲线不变，录屏看过全程整屏连贯。

## 三端检查

- 网页与 iOS 同时改：页头透明与胶囊、只读标签、定金加重、分隔线。已看网页手机宽度的浅色和深色。
- `PageHead.tsx`、`Seg.css` 不用改：网页页头的透明和胶囊都写在 `layout.css`，`ObiChrome.swift`、`ShelfHeader.swift` 与它对应。
- `ReserveArtRow.tsx` 不用改：行尾状态和定金在 `ReserveStatus.tsx`、`ReservationCard.tsx`，封面与展开不变。
- `App.tsx`、`ShelfPage.tsx`、`Splash.tsx` 不用改：`LedgerTabs.swift`、`InventoryView.swift` 只换了切页状态的传法，`SplashView.swift` 只把缩放和曲线提成常量，数值不变。
- 只改 iOS：同步提示位置、切页性能、客户名与进度条。`MorePages`、`LedgerTabs`、`CoverWall`、`InventoryView` 对应的网页文件不用改，时长和曲线没变。
- 安卓随网页走，下次正式版下发。

## 关联
D-071 · 2026-12-24-ios-smoothness.md
