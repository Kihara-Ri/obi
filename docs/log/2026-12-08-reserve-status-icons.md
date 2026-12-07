# 2026-12-08 · 找专辑行尾状态改用图标

- **作者**：Claude
- **范围**：新增 `web/src/forms/ReserveStatus.tsx`；改 `pages/ReservationCard.tsx`、`pages/WantedList.tsx`、`pages/ReservationsPage.css`；文档 REGISTRY、CHANGELOG。

## 为什么改
- 用户（截图：委托列表行尾的「已找到」文字和「找到了」按钮）：这里的已找到能不能用图标表达，找到了按钮也一样。符合 AGENTS.md「少字、图标化」。

## 改了什么
- 同一个圆圈的两种状态，像待办勾选：待找是 32px 空心圆圈按钮（淡色勾，触控区外扩 6px），点了仍打开「找到了 · 添加专辑」；找到 / 入手是实心绿圈打勾。
- 在途换成底栏同款纸飞机（绿色描边圈），已交付是淡色方盒。
- 文字放进 `aria-label` / `title`：读屏、桌面悬停仍读得到；按钮的可访问名仍是「找到了」。
- 表单头部徽标原来共用 `.reserve-state.is-found` 的描边样式，收窄成 `.reserve-badge.is-*`，免得套到行尾圆圈上。

## 过渡检查
- 状态从待找变成找到 / 在途 / 交付时，行尾换成新元素（按状态 key 重新挂载），用 `reserve-pop` 由 0.6 缩放 + 淡入出现（`--dur`、`--ease-out`），不是一下换掉。
- 空心圆圈悬停时描边与颜色沿 `--dur` 过渡。

## 验证
- 375×812 深色：空心圈 32px、找到的实心绿圈打勾、已交付方盒；点空心圈打开「找到了 · 添加专辑」。
- typecheck、build、web 测试。
