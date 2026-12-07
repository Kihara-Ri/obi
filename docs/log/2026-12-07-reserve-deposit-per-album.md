# 2026-12-07 · 委托定金按张记，委托显示合计

- **作者**：Claude
- **范围**：
  - 服务端：`domain_reservations.py`（条目 `deposit`、`item_deposit`、自己想要的去掉定金）、`domain_reservation_ops.py`（新建 / 编辑条目带定金，`save_order` 的 `deposits`，交付按张抵扣）；`tests/test_reservations.py` 新增 `test_deposit_per_album`。
  - 前端：新增 `forms/ReserveDeposit.tsx`；改 `core/reservations.ts`（`orderDeposit`、`deliveryOf`）、`forms/ReserveAlbums.tsx`、`forms/ReservationOrderForm.tsx`、`forms/ReservationForms.tsx`、`pages/ReservationCard.tsx`、`forms/ReserveAlbumSearch.tsx`、`pages/ReservationsPage.css`。
  - 文档：`CHANGELOG.md`、`使用说明.md`、`docs/界面与功能定案.md`、`web/src/components/REGISTRY.md`。

## 为什么改
- 用户：定金改成对每一张设置然后加起来，而不是整体设一个定金；要注意在找的专辑有的还没有定价格。
- 测试时发现：搜「Rust in Peace」直接跳进同名致敬乐队（0 张专辑），看不到专辑本身。

## 改了什么
- 数据：条目新增可选 `deposit`（两位小数字符串），没有这个字段＝还没定。委托上的 `deposit` 保留为旧版整次定金，计入合计，第一次交付时抵扣（`depositSaleId`），新委托不再填；不自动拆到各张（拆法只有用户知道），编辑委托时提示分到每张后清空。自己想要的条目不存定金。
- 写入：`new_order` / `add_items` / `save_item` 的条目可带 `deposit`（空＝未定）；`save_order` 可带 `deposits: {条目 id: 金额或空}`。交付过的条目定金不改（静默保持）。
- 交付：`deliver` 抵扣本单交付这几张各自的定金，加涉及委托还没抵扣的整次定金；撤销售出时条目回到已找到，定金自然回到未抵扣。前端 `deliveryOf` 同口径。
- 界面：
  - 新委托 / 添加专辑：已选的每张右侧一个窄「定金」框（`AmountInput`，留空＝未定，手机走悬浮输入层），手动行多一个「定金（选填，元）」；标题写「已选 N 张 · 定金合计 ¥X · N 张未定」。
  - 编辑委托：去掉单一定金框，改为「每张定金」逐张列出（交付过的只读、写「已交付，定金已抵扣」）；旧整次定金有金额时才显示「整次定金（旧）」。
  - 条目表单：多一个定金框，交付后显示「定金（已抵扣）」。
  - 客户卡片：委托标题行「定金 ¥合计，已抵扣 ¥X，N 张未定」（一张都没填定金时不提未定），每张的说明行最前面写「定金 ¥X」。
- 搜索：结果里有别的艺人的同名专辑（名字比较忽略大小写、空格、开头 The）时不直接进艺人，照常先列艺人再列专辑；同名专辑出自该艺人本人（如《Megadeth》）时仍直接进。

## 过渡检查
- 已选专辑增删沿用 `Grow`（Collapse 高度展开 / 先收起再卸载）；定金框在行内，不改变行的出现方式。
- 合计与「N 张未定」是文字更新，不涉及容器尺寸变化。
- 编辑委托的「每张定金」随抽屉一起出现，沿用抽屉的开合动画；旧整次定金框按数据有无渲染，抽屉打开时就定，不在打开后增删。
- 手机金额输入沿用 `AmountInput` 的悬浮输入层动画。
- 客户卡片里委托标题、每张说明行只是文字变化，保存后列表沿用原有更新方式。

## 验证
- `python3 -m unittest tests.test_reservations`（8 项，含新增逐张定金：新建带定金 / 空着、负数拒绝、编辑委托逐张补填与清空、条目表单改定金、未知条目拒绝、只交付一张时抵 40 + 整次 5 = 45、交付后不能改、撤销后能改、自己想要的不存定金）。
- `python3 tools/run_tests.py`、`npm --prefix web run typecheck`、`npm --prefix web test`、`tools/browser_acceptance.sh`。
- 375 宽临时实例：小林的旧委托（整次 ¥30、4 张）显示「定金 ¥30.00，4 张未定」；编辑委托里给 Loveless 填 20、PINK 填 10（合计实时变成 ¥60.00 · 2 张未定），清空整次定金后保存，卡片变「定金 ¥30.00，2 张未定」，两张说明行显示各自定金。新委托搜「rust in peace」列出专辑（不再跳进同名乐队），选两张、一张填 25 一张空着，标题「已选 2 张 · 定金合计 ¥25.00 · 1 张未定」，保存后卡片「定金 ¥25.00，1 张未定」。
