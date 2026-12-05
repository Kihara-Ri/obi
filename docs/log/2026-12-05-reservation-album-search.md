# 2026-12-05 · 预定选专辑改成搜索点选，版本等买到后扫条码定

- **作者**：Claude
- **范围**：
  - 服务端：改 `domain_reservations.py`（条目可带 `albumId` / `source` / `year` / `cover`）、`domain_reservation_ops.py`（新增 `add_items`）；`tests/test_reservations.py` 加点选与 `add_items` 的用例。
  - 前端：新增 `forms/ReserveAlbumSearch.tsx`、`forms/ReserveAlbums.tsx`；改 `forms/ReservationOrderForm.tsx`、`forms/ReservationForms.tsx`、`pages/ReservationCard.tsx`、`pages/ReservationsPage.css`、`core/reservations.ts`。
  - 文档：`CHANGELOG.md`、`使用说明.md`、`docs/界面与功能定案.md`、`web/src/components/REGISTRY.md`。

## 为什么改
- 用户：要的是能很容易搜索、确定要找哪张专辑的系统，而不是手填艺人和专辑名。
- 用户补充：添加要找的专辑时不必确认版本，只确认是哪张专辑；买到实物后再扫条码定版本。

## 改了什么
- 「要找的专辑」（新委托与「＋ 添加专辑」共用 `AlbumsField`）：搜索框 + 搜索钮（回车也搜），调查询页同一个 `/api/catalog/search`，结果按专辑列出封面、专辑名、艺人、年份、类型（EP / 单曲），点一下选中（右侧 ✓），再点取消；已选的列在搜索框上方，可移除。搜不到时「搜不到？手动填写」加一行专辑名、艺人、版本要求。20 秒超时，失败的资料源照查询页口径提示。
- 条目存 `albumId`（MusicBrainz release group / Discogs master）、`source`、`year`、`cover`（只收 https）；手动填写的没有。编辑条目只改文字，这些字段保留。
- 已有委托的「＋ 添加专辑」改走 `add_items`（一次加多张），条目表单只用于编辑已有条目，顶部显示封面、年份和「版本等买到后扫条码确定」。
- 卡片上每张用封面替代原来的状态圆点：已找到加绿色描边，已交付变淡；封面失败时退回 CAA 专辑封面，再退回首字占位。
- 找到了 → 添加专辑（扫条码定版本）流程不变，匹配仍按专辑名 + 艺人。

## 过渡检查
- 已选列表、手动行的增加：`Grow` 挂载后下一帧把 `Collapse` 打开，高度从 0 展开。
- 已选、手动行的移除：先把 `Collapse` 收起（280ms，与 `--dur-slow` 一致），结束后再从草稿里删掉，不会瞬间消失。
- 搜索结果出现：`.reserve-hits` 走 `reserve-fade` 淡入；结果项选中 / 取消：`.reserve-check` 背景、颜色走 `--dur` 过渡。
- 卡片封面状态变化（已找到描边、已交付变淡）：`box-shadow` / `opacity` 走 `--dur` 过渡。
- 抽屉开合、页内列表增删沿用已有抽屉动画与 `useListFlip`，未改。

## 验证
- `python3 tools/run_tests.py`、`npm --prefix web run typecheck`、`npm --prefix web test`、`tools/browser_acceptance.sh`。
- 375 宽临时实例：「＋ 添加专辑」搜「Pink Boris」出 5 条带封面结果，点选 PINK + 手动一行，提交「添加 2 张」，卡片出现两条（PINK 带封面、手动的首字占位）；条目表单顶部显示封面与年份；页头「新委托」里有搜索区。控制台只有已知的 service worker 抓取报错。

## 出现的问题
- 手机上文本框会弹出应用自己的输入面板，盖住抽屉底部按钮，测试时先点面板「完成」再提交（应用原有行为，未改）。

---

# 追加 · 预定改成「找专辑」，加上自己想要的

## 为什么改
- 用户：需要的不只是别人的委托，还有自己想要的。用户在三个方案里选了「同页分『想要｜委托』」，自己想要的找到并扫码入库后「记为已入手，收进历史」。

## 改了什么
- 范围：服务端 `domain_reservations.py`（文档加 `mine`、`ME`、`MINE_LIMIT`、`mine_owner`、`linked_ids`）、`domain_reservation_ops.py`（条目操作对 `personId = me` 走想要清单）、`storage.py`（自己想要的「找到」不查上架）；`tests/test_reservations.py` 加 `test_my_wanted_list`。前端新增 `pages/WantedList.tsx`；改 `pages/ReservationsPage.tsx`、`core/reservations.ts`（`mine`、`ME`、`mineOwner`、`matchWanted` 带上想要清单）、`forms/record/ReserveLink.tsx`、`forms/RecordForm.tsx`、`forms/ReservationForms.tsx`、`forms/ReservationOrderForm.tsx`、`pages/MorePage.tsx`、`components/AppNav.tsx`、`core/modules.ts`、`pages/ReservationsPage.css`。
- 页面改名「找专辑」（路由仍 `#reserve`），顶部 `Seg`「想要 N｜委托 N」，记住上次一侧；页头动作随一侧「添加」/「新委托」。更多页这一行显示「想要 N · 委托 N 人」。
- 想要：一张卡逐条列待找的（封面、专辑名、艺人、年份、「找到了」），「＋ 添加专辑」；已入手的收进「已入手 N 张 ›」。「找到了」打开添加专辑，横幅写「你想要的」，保存后记为已入手（提示「已入库，记为已入手」）。普通添加对上想要清单时弹「这张在你的想要清单里」→「记为已入手」/「不是这张」；客户委托优先匹配。
- 自己想要的不进 `reserved_ids`：不带「已预定」标签、不挡上架；一张副本只能关联一个条目（客户或自己），用 `linked_ids` 检查。
- 旧数据没有 `mine` 时按空清单。

## 过渡检查
- 「想要｜委托」切换：`Seg` 滑块（`persistKey` 让重挂后仍滑过去）+ `TabPanel` 按方向滑入淡入。
- 已入手历史的展开 / 收起：`Collapse` 高度过渡，箭头旋转走 `--dur`。
- 想要清单增删、待找 → 已入手：`useListFlip` 的键带上 `mine` 与 tab，条目平滑重排、新条目淡入；状态字 `reserve-state` 按 `key` 重挂淡入；封面的已入手描边走 `box-shadow` 过渡。
- 页头动作文字随一侧换（「添加」/「新委托」）：按钮本身不变，只换文字，不涉及容器变化。

## 验证
- 375 宽临时实例：「想要」空状态 → 页头「添加」搜「Heaven or Las Vegas」（第一次 MusicBrainz 正忙，错误提示正常显示，重试后出 4 条），选 Cocteau Twins 一张，「添加 1 张」后列表出现带封面的一条，分段显示「想要 1」；用接口把它关联到一张国内副本，刷新后显示「想要的都已入手」和「已入手 1 张」，展开后有绿色描边与「已入手」；切到「委托」，页头变「新委托」，原有客户卡片不变。控制台只有已知 service worker 报错和服务停开时的连接失败。
