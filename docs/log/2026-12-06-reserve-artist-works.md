# 2026-12-06 · 找专辑：输入艺人名直接按分类挑他的专辑

- **作者**：Claude
- **范围**：
  - 服务端：新增 `server/artist_browse.py`（`search_artists`、`browse_works`）；`server/routes.py` 加 `/api/catalog/artists`、`/api/catalog/artist-works`；新增 `tests/test_artist_browse.py`。
  - 前端：新增 `forms/ReserveArtistWorks.tsx`；改 `forms/ReserveAlbumSearch.tsx`、`pages/ReservationsPage.css`。
  - 文档：`CHANGELOG.md`、`使用说明.md`、`docs/界面与功能定案.md`、`docs/HTTP接口一览.md`、`web/src/components/REGISTRY.md`。

## 为什么改
- 用户：输入艺人名时应该返回这位艺人的专辑（像艺人抽屉那样按 专辑 / EP / 单曲 / 现场 / 精选 分类），再从里面选；原来只按专辑名匹配，搜「The Smashing Pumpkins」出来的是一堆同名专辑。
- 用户选定：名字对上就直接进作品。

## 改了什么
- 搜索同时查专辑和艺人（MusicBrainz 艺人搜索，最多 8 位）。名字或别名与查询完全一致（忽略大小写与开头 The，取得分最高的那位）时直接进入该艺人的作品；「‹ 其他结果」回到候选艺人与专辑结果。没有完全一致时，结果先列「艺人」（点进去看作品）、再列「专辑」。
- 作品视图：艺人名、类型 · 地区 · 说明；分类胶囊带数量（还在读时带「+」），默认第一个有作品的分类（通常是专辑）；每张带封面（艺人目录同一个 `/api/artists/artwork/<mbid>`，失败退回 CAA，再退回首字）和年份，点一下选中 / 取消，选中的仍只记专辑（release group），不选版本。
- 作品逐页读（每页 100，最多 10 页），与艺人目录共用 `artist-cache/release-groups/` 页缓存（7 天新鲜，来源失败时用旧缓存）；写入新页后重建封面白名单。不要求艺人在库里，也不写身份绑定。
- 资料库限流：服务端遇到不超过 8 秒的冷却等一次再请求；前端每页遇到 503 自动再试 3 次（间隔 2.5 秒），仍失败时保留已读到的作品，提示「后面的作品没读完」并给「重试」。艺人搜索失败时专辑结果照常显示，并提示「艺人搜索暂时不可用」。

## 过渡检查
- 结果列表 ↔ 艺人作品：包在 `TabPanel`（plain）里，进入艺人从右侧滑入，「‹ 其他结果」从左侧滑回。
- 分类切换：列表 `key` 换成分类，`.reserve-hits` 走 `reserve-fade` 淡入；胶囊底色、文字、数字颜色走 `--dur` 过渡。
- 作品选中 / 取消：`.reserve-check` 沿用 `--dur` 过渡；加入「已选」走原有 `Grow`（Collapse 高度展开）。
- 新页读到后列表追加、数字更新：在同一列表里追加，不整体替换。
- 抽屉开合、页内列表增删沿用已有动画，未改。

## 验证
- `python3 tools/run_tests.py`（697 项）、`npm --prefix web run typecheck`、`npm --prefix web test`、`tools/browser_acceptance.sh`。
- 375 宽临时实例：搜「The Smashing Pumpkins」直接进入艺人作品（专辑 14 / EP 7 / 单曲 13 / 现场 45 …，封面陆续出现）；搜「clash」进入 The Clash（专辑 6 / EP 1 / 单曲 29 / 现场 26，与艺人抽屉一致），点 London Calling 进入已选（CAA 封面），切到 EP，「‹ 其他结果」滑回艺人列表与专辑结果，「添加 1 张」后想要清单出现 London Calling。测试中 MusicBrainz 多次限流，第一次读第 2 页失败促成了前端自动重试。
