# 2026-12-08 · 找专辑：点了「找到了」可以在原处再点取消

- **作者**：Claude
- **范围**：`web/src/forms/ReserveFound.tsx`（`markFound` / `unmarkFound` 合为 `toggle`）、`web/src/forms/ReserveStatus.tsx`（`StateMark.onUndo`）、`web/src/pages/ReservationCard.tsx`、`web/src/pages/WantedList.tsx`、`web/src/pages/ReservationsPage.css`、`web/tests/browser/reserve-found-acceptance.mjs`

## 改了什么
用户（手机截图）：点击找到以后，无法再次点击原处取消。行尾的实心绿圈原来只是一个图标。现在点圆圈记的、还没入库关联的「已找到 / 已入手」，绿圈变成按钮，再点一下退回待找（委托）/ 想要（自己），提示条上可撤销（撤销 = 再记为找到）。已关联库里副本的绿圈仍只是图标：退回会解除关联，太容易误点，照旧在条目详情里点「不是这张」。

## 出现的问题
加验收时发现撤销失败：提示条的「撤销」拿的是点圆圈那一刻的 `app`，里面的委托版本号已经过时，服务端按版本冲突拒绝。原来「记为找到」后马上撤销也有同样的问题。

## 怎么解决的
记为找到和退回待找合成一个 `toggle`，撤销时用这一步服务端返回的新版本号，不再读旧的 `app.state`。放弃：在撤销时重新拉一次状态（多一次请求，且仍可能和刷新赛跑）。

## 可能带来的新问题
- 别处（比如另一台设备）在这期间改了委托，撤销会照常报版本冲突，提示里写明，需要手动再点。
- 已验证：类型检查、web 测试 244 项、`reserve-found-acceptance.mjs`（记为找到 → 再点绿圈退回待找、「待入库」消失 → 撤销回到找到 → 扫码入库关联）。

## 过渡检查
- 空心圈 ↔ 实心绿圈切换：两者都带 `reserve-pop` 弹入（空心圈这次也加上了，原来从绿圈退回时是硬切）；绿圈按钮按下略缩，`transform` 过渡。
- 「待入库」小字随状态出现 / 消失、行高跟着变：`ReservationsPage` 的 `useListFlip` 键里本来就有每张的状态，退回待找和撤销都会让后面的行平滑移动；想要清单里退回想要时这张从「已入手」挪回上面，同样走 `useListFlip`。

## 关联
2026-12-08-found-first.md
