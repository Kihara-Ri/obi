# 2026-12-08 · 预定条目表单：绿圈修正与复制框点亮效果

- **作者**：Claude
- **范围**：新增 `web/src/forms/ReserveCopyQuery.tsx` / `.css`；`ReserveItemHead.tsx`、`pages/ReservationsPage.css`、`components/REGISTRY.md`；浏览器验收 `cover-fly-acceptance.mjs`

## 改了什么
- 已找到的条目点开时，封面绿圈在手机上常常只显示一部分（用户实机截图），过一会儿才补全。改为画在封面内侧。
- 「艺人 专辑名 CD」整行复制：右侧改成黄色圆钮、只放图标；复制成功整块点亮（用户要求「像被激活一样，酷一点」），1.6 秒后熄灭。

## 出现的问题
- 绿圈原是 `.reserve-head-cover` 的外圈 `box-shadow`（框外 2px）。封面飞入时大封面先 `visibility:hidden`、落地再显示，iOS Safari 对带 `overflow:hidden` + 圆角元素的框外阴影只重画了一部分。
- `ReservationsPage.css` 已近 200 行上限。

## 怎么解决的
- 绿圈改成 `::after` 覆盖层的 `inset` 阴影，完全在封面自身范围内，显示时随元素一起重画；没去改飞行逻辑（飞行是库存详情等共用的，问题只在框外绘制）。
- 复制框拆成独立组件 `ReserveCopyQuery`（自带 CSS），`ReservationsPage.css` 去掉原样式。「已复制」文字改为 `role=status` 读屏播报，视觉上只有对勾。每次复制计数作 `key`，连点也会重播动画。
- 放弃：完成后在按钮里保留「已复制」小字（用户明确要只有图标）。

## 过渡检查
- 点亮：边框色、底色、外发光、文字色走 `--dur-slow` `--ease-soft` 过渡；熄灭同一过渡反向，不跳变。
- 扫光：一层渐变从左到右平移 0.7 秒（`--ease-soft`），播完自然淡出；黄圆钮底色随 `--dur` 淡出，只留一个绿色对勾（用户定：和专辑名旁的复制钮一样，不要圆形轮廓），对勾一笔画出（`pathLength=1` 的折线，`stroke-dashoffset` 1→0，0.42 秒、先顿 0.08 秒等圆钮淡出；用户要「像笔画出来」）；框仍是黄色点亮。
- 按下：整框 `scale(.985)` 走 `--dur-fast` `--ease-out`；圆钮悬停换 `--accent-strong` 走 `--dur`。
- 绿圈：随大封面在飞行落地时一起出现（与原先一致），不再缺角。
- 减少动态效果：不扫光、对勾直接画好，点亮 / 熄灭只保留颜色过渡。

## 可能带来的新问题
- iOS 实机未复测（这台机器上没有 iOS Safari）；修法不再依赖框外重绘，原理上不会复发。绿圈现在压住封面边缘 2.5px。
- 已验证：`typecheck`、`build`、`npm --prefix web test`（244 项）、`cover-fly-acceptance.mjs`（iPhone 13 视口：复制后框带 `is-done`、读屏「已复制」、圆钮无文字；已找到绿圈为 inset）及截图；`tools/browser_acceptance.sh` 全部通过。

## 关联
2026-12-08 用户截图反馈
