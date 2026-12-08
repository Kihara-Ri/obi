# 2026-12-08 · 委托页第一次打勾整列错开；打勾效果重做

- **作者**：Claude
- **范围**：`web/src/pages/useListFlip.ts`；`web/src/forms/ReserveStatus.tsx` / 新增 `ReserveStatus.css`（从 `pages/ReservationsPage.css` 挪出状态圆圈样式）；`ReservationCard.tsx`、`WantedList.tsx`；`components/REGISTRY.md`；浏览器验收 `reserve-found-acceptance.mjs`

## 改了什么
- 用户截图：每次刚进委托页，第一次打勾整列专辑往右错开再斜着飞回；之后同样操作不会。修好。
- 打勾 / 取消打勾效果重做（用户要求「做得更好一点」）。

## 出现的问题
- `useListFlip` 每次渲染在 `useLayoutEffect` 里量一遍条目位置，下次排序变化时拿这份旧位置做 FLIP。进委托页时 `TabPanel` 正在播滑入动画（CSS `tab-panel-in`，带横向位移），第一次量到的位置带着这段偏移；之后到打勾前没有再渲染，打勾导致排序变化时就用了这份偏的位置，整列从右边斜着飞回来。之后再点时位置已是静止时量的，所以只出现一次。
- 探针实测：修前第一次打勾每行动画首帧 `translate(18px, …)`，修后 `translate(0px, …)`。
- 原先「找到了」空心按钮和实心绿圈是两个不同元素，打勾要等服务端返回才换元素，中间没有过渡，取消也是跳变。

## 怎么解决的
- `useListFlip` 量完后看页面本身或其祖先 / 后代上有没有正在播的有限时长动画，有就等它们 `finished` 后重量一次（期间若已有新的测量则不覆盖）。不改 `TabPanel`，别处进场动画也一并受益。
- `FoundButton` + 可点 `StateMark` 合成一个 `FoundToggle` 按钮：点下先乐观切换（`aria-pressed`），再等服务端；只在用户点过或状态真变了时加 `is-touched` 才播动画，进页面、刷新不会乱动。其他状态仍是静态 `StateMark`。
- 放弃：给 `TabPanel` 滑入结束发事件再让列表重量（要改公共组件，且别的进场动画照样会踩）。

## 过渡检查
- 打勾：底色、边框、对勾颜色走 `--dur` 过渡；圆圈 `scale .8→1.12→1` 弹一下（`--ease-out`），外面一圈淡绿光环放大到 1.75 倍淡出（0.5 秒），对勾 `pathLength=1` 折线 `stroke-dashoffset 1→0` 画出（先顿 0.06 秒）。
- 取消：绿底、绿边平滑褪成空心，对勾退成半透明灰，圆圈轻缩回弹；不跳变。
- 按下：`scale(.88)` 走 `--dur-fast`。
- 列表：第一次打勾的 FLIP 只做纵向重排，不再横向斜飞。
- 减少动态效果：不弹、不画、不放光环，只保留颜色过渡。
- 截了深色下 0 / 50 / 110 / 180 / 260 / 450 ms 的帧序列核对两段动画。

## 可能带来的新问题
- 页面上若挂着无限循环的动画（如加载转圈）不会等（只等有限时长的）；有限动画很长时，重量会推迟到它结束，期间若刚好打勾仍用旧位置（实际只有滑入、进场这类不足半秒的）。
- iOS 实机未复测。
- 已验证：`typecheck`、`npm --prefix web test`（244 项）、`reserve-found-acceptance.mjs`（新增：第一次打勾 300ms 内变实心、条目无横向位移；再点退回、撤销回到已找到）、`cover-fly-acceptance.mjs`。

## 关联
- [2026-12-08-export-share-expired.md](2026-12-08-export-share-expired.md)
