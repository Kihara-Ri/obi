# 2026-12-07 · 找专辑：想要｜委托放进顶栏，切换不再残留

- **作者**：Claude
- **范围**：前端 `pages/ReservationsPage.tsx`、`pages/ReservationsPage.css`；`CHANGELOG.md`、`docs/界面与功能定案.md`。

## 为什么改
- 用户（截图：切到「想要」时，空状态下面叠着一串半透明的 Megadeth、Guns N' Roses 等委托专辑）：想要和委托切换的时候有显示问题，并且换一下这两个界面的切换方式。

## 原因
- 页面用 `useListFlip` 做条目重排，`tab` 被拼进了 orderKey，scope 却固定为 `reserve`。切换一侧时，钩子把上一侧所有行当成「被移除」，逐个放替身在原位淡出、缩小，叠在滑进来的新一侧上面。

## 改了什么
- 一侧（`tab`）改为 `useListFlip` 的 scope（`reserve|mine` / `reserve|orders`），orderKey 只含条目；钩子对 scope 变化只刷新记录、不放替身，切换交给 TabPanel 的方向滑入。
- 切换方式：手机顶栏中间改成「想要 N｜委托 N」分段胶囊（复用 `.title-switch`，和库存｜展示同一做法），下面那条分段条在手机上隐藏；桌面仍显示「找专辑」标题和标题下的分段条。

## 过渡检查
- 切换一侧：TabPanel 方向滑入，分段胶囊的滑块沿用 `Seg` 的移动动画；不再有替身淡出。
- 条目增删、找到、交付：仍在同一 scope 内，沿用 `useListFlip` 的重排与替身。

## 验证
- `npm --prefix web run typecheck`、`npm --prefix web run build`。
- 375 宽临时实例：顶栏中间是「想要 1｜委托 8」，下面没有单独的分段条；从委托切到想要后 120ms 截图，只有想要一侧在滑入，没有委托的行残留，页面里也没有替身节点。1280 宽：顶栏胶囊隐藏，「找专辑」标题和分段条照常显示。
