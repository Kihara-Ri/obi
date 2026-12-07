# 2026-12-07 · 找专辑结果行：圆钮选中、封面放大、文字展开详情

- **作者**：Claude
- **范围**：
  - 前端：新增 `forms/ReserveHit.tsx`、`forms/ReserveAlbumDetail.tsx`、`components/ui/lightboxSource.ts`；改 `forms/ReserveAlbumSearch.tsx`、`forms/ReserveArtistWorks.tsx`、`components/ui/Lightbox.tsx`、`pages/ReservationsPage.css`。
  - 文档：`CHANGELOG.md`、`使用说明.md`、`docs/界面与功能定案.md`、`web/src/components/REGISTRY.md`。

## 为什么改
- 用户（看着 Megadeth 作品列表）：现在点一整行就直接打钩，希望在打钩的位置点才打钩；点专辑封面能像别的界面一样放大，同时保持整体性；点中间部分能显示更详细的信息。

## 改了什么
- 专辑搜索结果和艺人作品共用一行 `ReserveHit`，分三块：
  - 封面：带 `.cover-zoom`，所在列表带 `.cover-zoom-group`，点开全局灯箱，从缩略图的位置放大，同一列表（当前分类）里左右翻看；大图取 `data-full`（艺人作品 500px 封面，专辑结果是原封面或 CAA front-500），列表里没读到小图的也能在灯箱里看到。
  - 中间文字（`button`，`aria-expanded`）：就地展开 / 收起详情 `ReserveAlbumDetail`，第一次展开才读取，之后保持挂载，以便收起时有动画。
  - 右侧圆钮（`aria-pressed`，「＋」/「✓」）：唯一的选中 / 取消入口。
- 详情：
  - 事实行（艺人作品：首发日期 · 类型；专辑结果的行内已有艺人 · 年份 · 类型，不重复）。
  - 资料库版本：查询页同一个 `/api/catalog/versions`（medium=auto），写「资料库里 N 个版本 · CD x · 黑胶 y」，列前 4 个（地区 · 日期 · 介质 · 厂牌 · 品番），其余写「还有 N 个，买到后扫条码会对上具体那一版」。
  - 曲目：第一个实体候选的 `/api/release-details`，用现成 `Tracklist`，上方注明按哪一版。
  - 来源链接：MusicBrainz release group 或 Discogs master。
  - 出错时给「重试」；已读到的版本留着，只补读曲目。
- 「其他结果」与艺人入口的箭头改用 `Chevron`，不写箭头字符。
- 灯箱：把「点了什么、同组有哪些图」拆到 `ui/lightboxSource.ts`（纯函数），`Lightbox.tsx` 只多认 `.cover-zoom img`。`Lightbox.tsx` 仍在 `.ai-kit/legacy.txt` 里（379 行），手势与物理部分这次没动，留待单独拆分。

## 过渡检查
- 详情展开 / 收起：`Collapse` 高度过渡，下面的结果行顺势移动；详情内容走 `reserve-fade` 淡入；读取完成后版本、曲目在已展开的容器里出现，高度由 `Collapse` 跟随。
- 中间的 `Chevron`：`[aria-expanded=true]` 时旋转，沿用组件自带过渡。
- 圆钮：底色、文字颜色走 `--dur` 过渡，按下有 scale；加入「已选」沿用原有 `Grow`。
- 封面灯箱：开合用灯箱原有的 WAAPI 缩放（从缩略图位置放大 / 收回），翻看沿用滑动轨道；大图未缓存时沿用灯箱原有的「读取中转圈 → 模糊到清晰」显现。
- 艺人作品与结果列表之间的切换、分类切换沿用已有动画，未改。

## 验证
- `npm --prefix web run typecheck`、`npm --prefix web test`（233 项）、`python3 tools/run_tests.py`（697 项）、`tools/browser_acceptance.sh`。
- 375 宽临时实例：搜「megadeth」直接进入艺人作品（专辑 17 / EP 2 / 单曲 32 / 现场 11 …）；点 Peace Sells 的文字展开详情（首发 1986-07-20 · 专辑；资料库里 30 个版本 · CD 20 · 黑胶 5 · 其他 5；日本 · 1987-05-01 · CD · Capitol Records · CP32-5400 等；曲目 8 首），「添加」按钮仍是灰的、没有选中；点右侧圆钮变「✓」、页头「已选 1 张」、按钮变「添加 1 张」；点封面从缩略图放大为「2 / 17」，方向键翻到第 3 张（列表里尚未读到小图的 So Far, So Good… 在灯箱里正常显示），Esc 收回。艺人搜索繁忙时的专辑结果里点 Maximum Megadeth 封面打开「2 / 10」。资料库繁忙时曲目一度读取失败，显示「重试」，再试成功。
