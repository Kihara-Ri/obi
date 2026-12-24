# 2026-12-24 · 委托页按钮移到上面，iOS 找专辑页颜色和边距对齐

- **作者**：Claude
- **范围**：`ios/Obi/Reserve/{ReserveRootView,ReserveCustomerList,ReserveCustomerRows}.swift`、`ios/Obi/Components/ObiList.swift`、`web/src/pages/{ReservationCard,WantedList}.tsx`、`web/src/pages/ReservationsPage.css`

## 改了什么

- 「交付 N 张」「新委托」「导出」移到客户名字下面。交付是黄色主按钮，只在有可交付的专辑时出现。
- 「添加专辑」移到每次委托标题行的右边，缩短成「添加」。点标题仍是编辑这次委托。
- 「想要」一侧去掉列表末尾的「添加专辑」，页头右上角已有「添加」。
- iOS 新增 `obiCardRows()`，找专辑页的卡片用面板底色、网页的分隔线和 14 的左右边距。

## 出了什么问题

- 四个操作排在卡片最后，一位客户几十张专辑时要一直滑到底。
- iOS 这一页没有指定行底色和强调色，落回系统的灰底、蓝字和 20 的边距，和其他页面不一样。

## 怎么解决的

- 两端都把操作上移，说明写进 `docs/界面与功能定案.md`。
- 按钮样式放进 `ReservationCard.css`，`ReservationsPage.css` 已到 200 行上限。
- 网页浏览器验收脚本改用新的「添加」按钮。

## 可能带来什么新问题

- iOS 卡片圆角仍由系统列表决定，比其他页面略大。
- iOS 收件箱和待处理两页用的也是系统灰底，这次没有改。

## 过渡检查

- 「交付」「导出」出现或消失：网页的列宽从 0 展开，旁边的按钮跟着移动；收起途中保留原来的张数。iOS 由 `ledgerAnimation` 带动，按钮淡入淡出。
- 「添加」：委托完成后整段收进「已完成」，沿用原有过渡。
- 按钮行一直有「新委托」，高度不变，不会推动下面的专辑。

## 三端检查

- iOS：改动如上，对照 `ReservationCard.tsx`、`WantedList.tsx`、`ReservationsPage.css`、`ReservationCard.css`。
- 网页：同一布局。底色和边距原本就对，只有 iOS 需要改。
- 安卓：随网页走，下次正式发版生效。

## 关联

- 无
