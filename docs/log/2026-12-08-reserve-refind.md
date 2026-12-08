# 2026-12-08 · 找专辑：取消已找到后能找回库里那张

- **作者**：Claude
- **范围**：新增 `web/src/forms/ReserveFound.tsx`；改 `core/reservations.ts`（`lastRecordId`、`stockMatches`）、`pages/ReservationCard.tsx`、`pages/WantedList.tsx`、`pages/ReservationsPage.css`；后端 `domain_reservations.py`（`clean_item` 保留 `lastRecordId`）、`domain_reservation_ops.py`（`unlink` 记下、`found` 清掉）；测试 `tests/test_reservations.py`；文档 REGISTRY、CHANGELOG。

## 为什么改
- 用户（截图：Use Your Illusion I 取消了已找到）：取消了已找到就加不回去了。原因：空心圆圈只会打开「找到了 · 添加专辑」，那是新建一张副本；库里已有的那张没有入口重新关联。

## 改了什么
- 取消关联时服务端把原副本记在条目的 `lastRecordId`，重新关联后清掉。
- 点空心圆圈：先算库里可关联的副本（在库 / 在途、未上架、未关联任何预定），排序为上次那张 → 专辑名一致 → 同一艺人。有就打开「找到了」抽屉，列「库里已有」，整行点选（右侧圆圈变实心绿勾），「记为已找到 / 已入手」关联；上次那张或同名的预选，只是同艺人的不预选。下面「入库新的一张」走原来的添加专辑。没有就和以前一样直接打开添加专辑。

## 过渡检查
- 「找到了」是普通抽屉，沿用抽屉的滑入 / 推入（入库新的一张推入下一层，返回可回到列表）。
- 选中行的描边、右侧圆圈的底色 / 描边 / 勾的颜色都沿 `--dur` 过渡。
- 关联后行尾空心圈换成实心绿勾，沿用 `reserve-pop`。

## 验证
- 测试实例 375×812 深色：把 PINK 关联到一张库存再取消，点空心圈出现「找到了 · 库里已有」，那张排第一且已选中；点「记为已找到」后行变已找到。
- 后端 `test_reservations`、全部 707 项；web typecheck、build、234 项测试。
