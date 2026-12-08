# 2026-12-08 · 售出中显示委托定金；清掉一笔重复的旧版整次定金

- **作者**：Claude
- **范围**：`web/src/types.ts`（`Sale.reservation`）、`web/src/pages/SaleCard.tsx`、`web/src/pages/ShippingPage.tsx`、`web/src/styles/sales.css`、`web/tests/browser/cover-fly-acceptance.mjs`；线上数据一次修正（见下）

## 改了什么
用户问：定金怎么算进售出中的预期收益？现状：交付时成交价按全价记，定金只记在销售单的 `reservation.deposit` 上，所以预计到手里本来就含定金，但界面上看不出来。现在售出中卡片费用行下另起一行「已收定金 ¥X，还需收 ¥Y」（Y = 成交价 − 定金，已确认收货的只写已收定金），售出中统计行加「含已收定金 ¥X」。未交付专辑的定金仍只在委托上。

线上数据：经用户同意（「金额的问题，你帮我解决」），通过 `Store.change_reservations` 的 `save_order` 把合成铝哥 12/05 那次委托的旧版整次定金 95.00 清为 0（它与 Rust in Peace 的逐张定金 95.00 重复），委托定金合计 475 → 380。先用 SQLite backup 备份到 `/opt/obi/data/before-clear-legacy-deposit-20261208-123832.sqlite3`；审计里留「修改委托」。

## 出现的问题
无。`update_sale` 只改费用字段，`reservation` 随销售单保留，修改费用后定金一行仍在。

## 怎么解决的
直接读销售单上已有的 `reservation.deposit`，不新增后端字段。放弃：把定金从预计到手里减掉（会让预计到手和成交口径不一致）。

## 可能带来的新问题
- 「还需收」按人民币成交价算；委托交付渠道是私人、人民币，日元单不会出现。
- 已验证：类型检查、web 单测；浏览器验收注入一笔售出中的委托交付，断言卡片「已收定金 ¥20，还需收 ¥…」和统计「含已收定金 ¥20」。

## 过渡检查
- 定金一行随卡片一起渲染，不单独出现 / 消失；统计行多一项文字，不新增容器。

## 关联
2026-12-08-order-count-deposit.md
