# 2026-12-08 · 点圆圈直接记为找到，之后再扫码入库

- **作者**：Claude
- **范围**：`domain_reservations.py`、`domain_reservation_ops.py`（`found` 可不带副本、`unlink`、`reserved_ids`、`deliver`）、`tests/test_reservations.py`、`web/src/forms/ReserveFound.tsx`（`markFound`）、`web/src/forms/ReservationForms.tsx`（扫码入库卡片）、`web/src/forms/ReserveFound.css`（新）、`web/src/pages/ReservationCard.tsx`、`web/src/pages/WantedList.tsx`、`web/src/core/reservations.ts`（`unlinked`、`matchWanted`）、`web/src/core/price-list.ts`、`web/tests/browser/reserve-found-acceptance.mjs`（新）、`tools/browser_acceptance.sh`

## 改了什么
用户：「打勾直接变成我已经找到了，不需要弹出任何要填写的信息，之后再在界面里面扫码填信息」。条目状态 found 允许没有 recordId（已找到、待入库）。行尾空心圆圈直接发 `found`（recordId 为空），不开抽屉，提示条带「撤销」（发 `unlink`）。待入库的行里写橙色「待入库」；条目详情头部下面一张「扫码入库」卡片，走原来的 `openFound`（库里同名先列出、否则添加专辑扫码），保存后 `found` 带上 recordId 关联。底部「不是这张」在待入库时叫「还没找到」，退回待找。添加专辑时的自动匹配（`matchWanted`）也认待入库的条目。委托清单导出：待入库的列在「已买到」，价格待定。

## 出现的问题
服务端原来要求 found 必须有 recordId，`reserved_ids`、`deliver` 直接取 `i['recordId']`，没有副本时会出 KeyError；`clean_item` 的 `elif lastRecordId` 也挂在 found 分支上。

## 怎么解决的
`clean_item` 只在 delivered 或带了 recordId 的 found 上校验副本；`reserved_ids` 只算有副本的；`deliver` 用 `.get`。`found` 动作：已交付、已关联、或已是待入库又不带副本时拒绝；带副本时照旧查重。放弃：前端乐观更新（全量刷新后再提示，避免与服务端不一致）。

## 可能带来的新问题
- 待入库的条目不能交付（交付按副本走），要先扫码入库。
- 进度数字、「已找到 N」统计把待入库也算作找到。
- 已验证：Python 全部单测（新增「先记找到、再关联、取消」）、web 单测、类型检查；浏览器验收 `reserve-found-acceptance.mjs`（手机视口：点圆圈不开抽屉、出现「待入库」，点开「扫码入库」选库里那张后服务端 recordId 正确），完整验收通过；人工看过行与卡片截图。

## 过渡检查
- 圆圈 → 绿色实心勾：沿用 `StateMark` 的 key 切换动画（与原来找到后的状态一致）。
- 「待入库」小字、「扫码入库」卡片随行 / 表单一起渲染；关联后「待入库」消失、行高变矮：`ReservationsPage` 的 `useListFlip` 键里加上「是否已关联」，关联前后算一次变化，后面的行平滑上移。
- 提示条沿用全局 toast 的进出动画。

## 关联
2026-12-08-order-count-deposit.md · 2026-12-08-sale-deposit.md
