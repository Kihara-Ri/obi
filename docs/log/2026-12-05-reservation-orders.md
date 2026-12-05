# 2026-12-05 · 预定改成客户 › 委托 › 专辑，修好 iOS 空日期框塌陷

- **作者**：Claude
- **范围**：
  - 服务端：改 `domain_reservations.py`（数据形状、旧版迁移、查找）；新增 `domain_reservation_ops.py`（写操作、交付、撤销回退）；改 `storage.py`（`state` 下发前 `clean`、`sell` 按委托抵扣）、`tools/update_release.py`（发布包加入新模块）；重写 `tests/test_reservations.py`。
  - 前端：改 `core/reservations.ts`、`forms/ReservationForms.tsx`、`pages/ReservationCard.tsx`、`pages/ReservationsPage.tsx`、`pages/ReservationsPage.css`、`pages/MorePage.tsx`、`forms/fields.css`；新增 `forms/ReservationOrderForm.tsx`。
  - 文档：`CHANGELOG.md`、`使用说明.md`、`docs/界面与功能定案.md`、`components/REGISTRY.md`。

## 为什么改
- 用户在手机上试用后指出：一位客户会时不时来新的委托，预定应该像一个长期的工作区。原来定金、约定日期挂在人身上，定金只抵一次，第二次委托就没有地方记定金和日期。
- 用户在三个方案里选了「客户 › 委托 › 专辑」：客户只有称呼和备注，每次委托单独记日期、约定日期、定金和几张专辑，交付时抵这次委托的定金，交付完的委托折叠进历史。
- 同一张截图里「约定日期」框塌成一条细线：iOS 上空的日期输入去掉原生外观后没有文字行高。

## 改了什么
- 数据：客户 = `{id, name, note, createdAt, orders}`；委托 = `{id, createdAt, due, deposit, note, depositSaleId?, items}`；条目不变。旧版（人身上有 `items` / `due` / `deposit`）在 `clean` 时转成一次委托，沿用人的 id 作委托 id；空的旧版人（没有条目、日期、定金）不生成委托。`state` 下发前也过一遍 `clean`，前端只见新形状。
- 接口：新增 `new_order`（客户给 id 或称呼，同名沿用，至少一张专辑）、`save_order`（已抵扣的定金不再改）、`delete_order`（有交付的不能删）；`save_item` 多带 `orderId`；`delete_item` / `found` / `unlink` 仍按客户 + 条目 id（条目 id 全局唯一，在客户名下查找）。`save_person` 只改称呼和备注。
- 交付：可跨委托一起交付；涉及的委托里还没抵扣过、定金大于 0 的各自记 `depositSaleId`，销售单 `reservation.deposit` 记抵扣合计。撤销售出按委托回退。前端 `deliveryOf(person, recordIds)` 同口径算出提示里的定金。
- 页面：卡片头是客户称呼和「进行中 N 次委托 · 累计 M 张」，点开改称呼、备注或删除客户。每个进行中的委托一段：「委托 MM/DD」、约定日期、定金（已抵扣标注）、备注、进度条、逐条专辑和「＋ 添加专辑」；点标题行编辑委托。交付完的委托收进「已完成 N 次委托 ›」。卡片底部「＋ 新委托」和不分委托的「交付 N 张」。页头动作改为「新委托」，摘要改为「N 位客户进行中」。
- 新委托表单：从页头进来先填客户（`datalist` 候选已有称呼），然后约定日期、定金、备注，再「要找的专辑」逐行填专辑名、艺人、版本要求，「＋ 再加一张」加行，多于一行时可「移除」。空行提交时丢掉。
- 日期框：`.field input[type=date]::-webkit-date-and-time-value{min-height:1.5em}`，空值也保有一行高度。

## 出现的问题
- `domain_reservations.py` 改完 253 行，超过 200 行上限：写操作拆到 `domain_reservation_ops.py`（`storage.py` 用 `reservation_ops.apply / deliver / undeliver`），发布包同步加入。
- 卡片嵌套 FLIP：试过让 `.reserve-card` / `.reserve-order` / `.reserve-item` 一起参与 `useListFlip`，父子同时位移会叠加，所以仍只让条目参与。
- 浏览器里留有一条旧包报错（`ReservationsPage.js` 读 `status`）：是旧前端代码读到新形状数据。当前包里那个位置是别的代码，重新加载后不再出现。见下面「可能带来的新问题」。

## 过渡检查
- 新委托表单的专辑行：新行挂载时 `Collapse` 收起，下一帧展开（高度 0fr → 1fr + 淡入）；「移除」先把行收起，`--dur-slow`（280ms）后再卸载，下面的行和「＋ 再加一张」随高度平滑上移。
- 「已完成 N 次委托」：内容放在 `Collapse` 里，展开 / 收起走高度过渡；右侧箭头旋转 90° 走 `--dur`。
- 委托交付完：这段从进行中移到折叠的历史里，后面的条目由 `useListFlip` 补位；整段委托本身不做位移动画（嵌套 FLIP 会叠加，见上）。
- 进度条宽度、状态圆点、状态文字的过渡沿用上一版（`--dur-slow` 宽度过渡、`reserve-fade`）。
- 编辑委托时定金框在已抵扣时禁用，是同一位置的状态变化，没有容器尺寸变化。
- 日期框：只是空值时补上行高，打开表单时就是这个高度，不是运行时变化。

## 可能带来的新问题
- 部署时已经打开、还在用旧前端代码的页面，拿到新形状的数据后「更多」和「预定」页会报错；重新打开应用即可（导航请求走网络优先，会拿到新代码）。
- iOS 空日期框的修复在桌面 Chromium 里无法复现，需在手机上确认。
- 同名客户沿用是按称呼完全一致判断的；两位同名客户需要用不同称呼区分。
- 已验证：`tests.test_reservations` 5 项通过（客户与委托增删改、同名沿用、版本冲突、找到后不能上架、跨委托交付各抵一次定金、已抵扣定金不能改、撤销回退、交付失败整单回滚、旧版数据迁移）。临时样例库 375 宽下：
  - 旧版数据（小林：定金 ¥50 已抵扣，三张）显示成一次委托，进度 1/3。
  - 页头「新委托」填「小林」、定金 30、加三行后移除一行再提交：加到同一位客户名下，第二次委托两张，定金 ¥30。
  - 「交付 2 张」：第一次委托的定金已抵扣，提示不再抵；交付后第一次委托收进「已完成 1 次委托」，点开能看到 3/3 已交付。
  - 编辑委托表单能打开。控制台只有原有的 service worker 报错和上面那条旧包报错。
