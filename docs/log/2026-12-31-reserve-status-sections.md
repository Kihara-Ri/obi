# 2026-12-31 · 委托清单按状态分段

- **作者**：Claude
- **范围**：委托卡片清单（网页与 iOS）

## 改了什么

- 每次委托分待找、已找到、已交付三段。待找展开，另两段收成一行。用户看过前后对比图后定案。

## 出现的问题

- 清单只按艺人排，要找的专辑和已经完工的混在一起。

## 怎么解决的

- 分段口径两端各一份纯函数（`core/reserve-sections`、`ReserveSections.swift`）并各有测试；段内沿用按艺人整理。
- 网页重排动画把收起段里的行当作不在页面上，原地开合后重新量位置。

## 可能带来的新问题

- 点圆圈记为找到后，那行会挪进收起的「已找到」；点错了要展开那段，或用提示条的「撤销」。

## 过渡检查

- 段标题和收起行出现、消失走 `Collapse` / `entryTransition`；展开收起走 `Collapse`、箭头旋转。
- 条目挪进收起段：网页原地淡出、下面各行 FLIP 补位；iOS 随列表动画移除。张数用数字过渡（iOS）。

## 三端检查

- 网页与安卓：`ReserveSections.tsx`、`ReservationCard.tsx`；安卓随网页，未单独验证。
- iOS：`ReserveSectionRows.swift`、`ReserveCustomerList.swift`。
