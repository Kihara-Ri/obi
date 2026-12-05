# 2026-12-05 · 预定：按人记录要找的专辑，找到后关联、交付抵定金

- **作者**：Claude
- **范围**：
  - 服务端：新增 `domain_reservations.py`；改 `storage.py`（`STATE_SETTINGS`、`change_reservations`、`sell` 交付、`sale_action` 撤销回退、三处上架入口拒绝已预定副本）、`server/routes.py`（`/api/reservations`）、`tools/update_release.py`（发布包加入新模块）；新增 `tests/test_reservations.py`。
  - 前端：新增 `core/reservations.ts`、`pages/ReservationsPage.tsx` / `ReservationCard.tsx` / `ReservationsPage.css`、`forms/ReservationForms.tsx`、`forms/record/ReserveLink.tsx`；改 `App.tsx`、`AppNav.tsx`、`MorePage.tsx`、`core/modules.ts`、`core/page-back.ts`、`pages/cardFly.ts`、`RecordForm.tsx`、`SaleForm.tsx`、`Cards.tsx`、`DetailDrawer.tsx`、`BulkBar.tsx`、`styles/shelf.css`、`styles/components.css`。
  - 文档：`CHANGELOG.md`、`使用说明.md`、`docs/界面与功能定案.md`、`components/REGISTRY.md`。

## 改了什么
- 数据：meta `reservations-v1` = `{revision, people:[{id, name, due, deposit, note, createdAt, depositSaleId?, items:[{id, artist, title, requirement, note, status, recordId?, saleId?}]}]}`。全清单版本号防两台设备互相覆盖（与展示组同一做法），随 `state.settings` 下发。
- 接口 `/api/reservations`：`save_person` / `delete_person` / `save_item` / `delete_item` / `found` / `unlink`，都带 `expectedRevision`。`found` 只接受库存或在途、未上架的副本，同一副本不能关联两条预定。有交付记录的人、已交付的条目不能删除。
- 交付：`/api/sales` 多一个可选的 `reservation`（预定人 id）。同一事务里把本单中该人已找到的条目记为已交付，第一次交付时记下 `depositSaleId`，销售单存 `reservation: {personId, name, deposit}`。本单里没有该人已找到的专辑时整单回滚。撤销售出时条目回到已找到，定金回到未抵扣。退款、退货不动预定状态。
- 上架：已找到、未交付的副本在批量上架、上架资料保存、闲鱼上架回执三处被服务端拒绝（「这张专辑是「X」的预定，不能上架」）。前端详情页不给「上架」，批量操作把它们从上架里排除，只保留下架。
- 页面 `#reserve`：「更多 › 记录 › 预定」（显示进行中人数），桌面侧栏「预定」。一位预定人一张卡片，显示称呼、约定日期、定金（抵扣后标「已抵扣」）、交付进度条，以及逐条的专辑名、艺人、版本要求和状态。待找的条目有「找到了」，已找到且在库的专辑汇总成「交付 N 张」。
- 「找到了」打开添加专辑（标题「找到了 · 添加专辑」），顶部显示「为 X 找 …」。手动录入时专辑名、艺人为空就带入预定内容，保存后自动关联。添加专辑表单仍要先用条码 / 唱片编号确认发行版，所以查询路径不预填标题，以免被当成已确认的版本。关联失败时副本仍已入库，只提示去预定页处理，不让表单停在错误上（否则重试会再建一张）。
- 普通添加：保存后专辑名一致、艺人一致（条目没写艺人时只比专辑名，忽略大小写、空格和常见标点）时，弹出「这张有人预定 · X预定了这张」，按钮是「不是这张」和「记为已找到」。
- 交付表单：标题「交付给 X」，不显示渠道行（固定「私人」，没有平台扣费），买家带入称呼。逐张填成交价，下方提示「已收定金 ¥X，还需收 ¥Y」。定金只是应收提示，成交价全价入账，利润不变。不记交付方式，一律邮寄。
- 库存卡片与详情加紫色「已预定 · 人名」标签。

## 出现的问题
- 条目按钮内文字居中：全局 `button` 是居中的 flex，短标题行的圆点和文字被推到中间。给 `.reserve-item-main`、`.reserve-name` 加了 `justify-content:flex-start`。
- 「为 X 找」与专辑名之间没有间距：`.preview .line` 不是 flex，`column-gap` 不起作用，所以加了 span 的左外边距。
- `RecordForm.tsx`（194 行）和 `SaleForm.tsx`（191 行）接近 200 行上限：匹配、关联、预填都放在 `forms/record/ReserveLink.tsx`，定金说明放在 `ReservationForms.tsx`。两个表单只加了参数和几行调用，分别是 199 和 192 行。

## 怎么解决的
- 服务端的校验和变换都是纯函数，放在 `domain_reservations.py`，`storage.py` 只管事务、副本校验和审计。`storage.py` 按规定保持单文件。

## 过渡检查
- 预定页条目新增、删除、状态变化：`useListFlip`（selector `.reserve-item[data-id]`），新条目淡入，删除的原地淡出，后面的条目平滑补位。卡片本身的高度变化跟着条目一起变，没有单独做高度动画；整张卡片增删时出现在列表末尾或消失，不做补位动画。
- 状态文字（待找按钮 → 已找到 → 已交付）：`key` 换成新状态后 `reserve-fade` 淡入；状态圆点的颜色走 `--dur` 过渡。
- 进度条宽度：`width` 走 `--dur-slow` `--ease-soft` 过渡。
- 「交付 N 张」按钮的出现和消失：跟着整张卡片随数据刷新，属于静态出现，没有加 `Collapse`。
- 添加专辑的「为 X 找」横幅：打开表单时就在，不是运行时出现。手动录入预填后，信息卡按原有表单的过渡展开（与手动输入专辑名、艺人时相同）。
- 匹配提示是一个抽屉，用抽屉自身的进出动画。交付表单的定金说明是同一位置的文字替换。

## 可能带来的新问题
- 关联的副本被移入回收站或删除后，条目仍是「已找到」，详情里写「关联的专辑已不在库里」，可以点「不是这张」回到待找；不会自动解除关联。
- 匹配只看专辑名、艺人是否一致，不看版本要求。版本对不上时由用户点「不是这张」。
- 没有给样例库加预定数据（`tools/seed_samples.py`），浏览器验收脚本也没有覆盖这个页面。这次只在临时样例库里手动验证。
- 已验证：`tests.test_reservations` 4 项通过（增删改与版本冲突、找到后不能上架与取消关联、部分交付、定金只抵一次、撤销回退、交付失败时整单回滚）。在临时样例库 375 宽下逐项走过：
  - 小林：定金 ¥50，三张，其中一张已找到。
  - 交付表单「交付给 小林」：成交价 150，显示「已收定金 ¥50.00，还需收 ¥100.00」；保存后该条目变为已交付，定金标「已抵扣」。
  - 「找到了」→ 先记录，专辑名、艺人自动带入；保存后条目变为已找到。
  - 普通添加 Heaven or Las Vegas / Cocteau Twins：弹出「小林预定了这张」，记为已找到。
  - 库存列表显示「已预定 · 小林」，详情只剩「编辑」「记录售出」。
  - 「更多」显示「预定 1 人」。
  - 控制台只有原有的 service worker 报错。
