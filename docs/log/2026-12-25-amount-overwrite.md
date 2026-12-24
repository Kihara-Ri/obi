# 2026-12-25 · 金额输入直接覆盖，账本表格、连接图标与找专辑页宽度

- **作者**：Claude
- **范围**：`web/src/forms/fields.tsx`、`web/src/components/McpSettings/`、`web/src/components/SettingsList/icons.tsx`、`ios/Obi/Components/OverwriteOnFocus.swift`、`ios/Obi/Trade/ExchangeButton.swift`、`ios/Obi/Shelf/StockExportOptions.swift`、`ios/Obi/Statistics/LedgerMoneyCharts.swift`、`ios/Obi/Account/MCPConnectionRow.swift`、`ios/Obi/Reserve/`、`ios/Obi/Components/{ObiCardRows,ObiList}.swift`、`ios/Design/`

## 改了什么

- 点进金额框时全选原来的数，输入即覆盖。改在两端共用的 `AmountInput` 和 `ExchangeAmount`，所有金额一起生效。
- iOS 账本每月明细四列都放得下。
- 已连接的 iOS 应用、Claude、ChatGPT 用各自的图标。
- iOS 找专辑页的卡片换成与其他页面相同的圆角 14 和描边。

## 出了什么问题

- 网页原来只在金额是 0 时全选，iOS 完全没有。
- 账本表格的张数说明固定 114 宽，金额一到四位数就排不下，退成横向滚动，利润列被切掉，也看不出能滑。
- 找专辑页用系统的分组列表，边距同样是 16，但圆角接近 26、没有描边，四角内收，看着比别的页窄。起初误判为边距问题，核对改动前的坐标才发现宽度没变。

## 怎么解决的

- 点按会在聚焦之后再放光标，所以两端都等一拍再全选，期间焦点移走就不选。
- 月份列的理想宽度只算「2026年12月」，说明文字自己折行，只在两项之间断开。仍放不下时先缩小一号字，最后才滚动。
- 系统没有改分组圆角的接口，改用普通列表自己画：`obiCardRows` 画中间，`ObiCardEdge` 画上下沿，不必知道哪一行在最后。
- 图标按服务端给的标记选，标记来自已验证的回调来源，不看自报名称。

## 可能带来什么新问题

- 想在原数后面补一位时，要再点一下放光标。
- 本机连接（如 Codex）无法核实来源，仍显示 `>_`。

## 过渡检查

- 全选只改选区，图标与原标记同一个圆形画框，无容器变化。
- 找专辑页的行增减、历史展开仍走 `entryTransition` 和 `ledgerAnimation`，下沿随最后一行移动。

## 三端检查

- iOS：以上四项。
- 网页：金额全选和连接图标，改了 `fields.tsx`、`McpMark.tsx`、`McpConnection.tsx`、`McpGroup.tsx`、`McpSettings.css`、`icons.tsx`。
- 网页不用改：`LedgerTable.tsx` 本来就让说明文字折行，`ReservationsPage.tsx`、`WantedList.tsx` 边距本来就是 16。
- 另一边不用改：`ExchangeInput.tsx` 只管换算，全选写在共用的 `fields.tsx`；`McpScopes.tsx` 只列权限，没有连接图标；`ObiChips.swift` 是选项按钮，没有金额框，iOS 的全选在 `OverwriteOnFocus.swift`。
- 安卓：随网页走，下次正式发版生效。

## 关联

- D-073

## 验证

- 网页测试 288 项、类型检查、iOS 应用测试 115 项、ObiKit 测试、文档、动效与组件对照检查均通过。
- 模拟器浅色、深色都看过账本表格、MCP 图标、找专辑页；真机已安装并能启动。
