# 2026-11-30 · 艺人作品目录去掉「可能已收藏」，改为已收藏 / 待确认

- **作者**：Claude
- **范围**：`server/artist_releases.py`（新）、`server/artists.py`、`server/routes.py`、`web/src/core/work-ownership.ts`（新）、`web/src/core/artists.ts`、`web/src/hooks/useReleaseCheck.ts`（新）、`web/src/components/ArtistProfile.tsx`、`web/src/components/ArtistCatalog/`（`WorkBadge`、`WorkDetail` 新建，`ArtistCatalog`、`ArtistWorkItem` 重写）、`web/src/forms/ArtistDrawer.tsx`、测试与文档

## 改了什么
用户觉得能确认的作品标成「可能已收藏」很奇怪（2026-11-30 定案）。现在已收藏只认精确对应：手动确认的关联，或副本 MusicBrainz 发行版所属的作品。后者由服务端现算，结果缓存在 `artist-cache/release-groups-of-releases.json`，不写账本，手动关联优先。

只有专辑名对上、且只对上一部作品时，标「? 待确认」。点开后问「这张是《X》吗？」，可以一键「是这张」，或点「换一部作品」进入选作品模式。「不是」不记忆。

作品行的标记换成三种：「✓ N 张」实底、「曾收藏」描边、「? 待确认」虚线框，靠形状、图标和文字区分；未收藏整行变淡。目录上方新增「全部 / 已收藏 N / 待确认 N」筛选。

新接口 `POST /api/artists/release-check`：每次最多核对 10 个发行版，前端循环调用直到核完。服务端在后台预取完作品目录后也会顺带核对。

## 出现的问题
- 样本库副本只有假的 MusicBrainz 发行版编号（`00000000-…`），预览里看不到「按发行版对上」的状态。
- 验证期间 MusicBrainz 间歇返回 503，艺人页多次显示限流提示，作品目录只读到前 100 项。

## 怎么解决的
- 发行版对应作品由后端单测覆盖（`tests/test_artists.py` 的 `test_release_id_maps_to_work_without_writing_ledger`、`test_release_check_stops_on_source_failure`）：同一发行版只查一次，404 记为无结果，缓存 30 天；不写账本；再次核对不联网；手动关联优先；来源不可用时停下并返回错误。
- 前端对应规则放进纯函数 `core/work-ownership.ts`，有 4 个单测（精确对应、标题唯一时待确认、多候选不猜、换绑后转为待确认、目录未读完时不误判未关联）。
- 曾考虑直接把标题唯一匹配算作已收藏，没有采用：违反「多候选必须人选，不按标题猜」，而且同名的重制版或现场版会算错。

## 可能带来的新问题
- 发行版核对要逐个请求 MusicBrainz（约 1.1 秒一个），副本多的艺人首次打开时，「已收藏」会在几秒内陆续出现。界面显示「正在按发行版核对 N 张副本…」。
- 没有 MusicBrainz 发行版编号的副本（Discogs、手动录入）当时只能靠手动确认；2026-12-01 起按条码补查（见下方补充）。
- 已验证：typecheck、`npm --prefix web test`、build、后端全量测试、`tools/browser_acceptance.sh` 全部通过。在样本库预览（手机 375×812，浅色和深色）实测 Pink Floyd：作品行显示「? 待确认」；点「是这张」后变为「✓ 1 张」，筛选计数同步更新；「换一部作品」进入选作品模式，可以取消。console 只有 MusicBrainz 限流的 503。

## 关联
`2026-11-20-artist-page-redesign.md`

## 补充：上线后整页「待确认」（2026-12-01）

- **现象**：部署后（v3.16.0-5-gca99a4c），Pink Floyd 艺人页所有对得上收藏的作品都显示「? 待确认」，没有一部是「✓ N 张」。
- **原因**：线上副本里 Dark Side（SICP 6562）、Atom Heart Mother、Final Cut 都存了真实的 MusicBrainz 发行版 ID，MusicBrainz 也能把它们对应到目录里的作品，数据本身没问题。问题出在打开艺人页时，作品目录与发行版核对同时请求 MusicBrainz，今天 MusicBrainz 频繁返回 503，客户端随即进入短冷却。核对在第一次失败时就静默停下，界面还写「副本没有可核对的发行版」，与事实不符。另有一类副本（如 Meddle WPCR-80125）只有 Discogs ID 和条码，没有 MusicBrainz 发行版 ID，旧规则覆盖不到。样本库用真实发行版 ID 复现到同样的停顿：24 秒内只核对完 1/4。
- **修复**：
  - 条码对应（用户 2026-12-01 定案）：没有发行版 ID 的副本按条码在 MusicBrainz 查发行版。只认同码（UPC-A 与补零 EAN-13 视为同码）；全属一部作品才算已收藏，分属多部或查不到仍待确认；只有唱片编号的不查。
  - 服务端核对遇到不超过 5 秒的限流冷却会等过去再继续，每次最多等 3 回。前端失败后分别等 6、15、30 秒自动重试，仍失败则显示「资料库繁忙 … 重试」。
  - 待确认的每张副本写明原因：还在核对、条码对到多部作品、资料库查不到、没有发行版或条码、改过名。
- **验证**：样本库在临时数据目录里给两张 Dark Side 分别设真实的发行版 ID 和只有条码，Meddle 设真实的 WPCR 条码。MusicBrainz 繁忙时界面显示「稍后自动重试」，最终 Dark Side 为「✓ 2 张」（两张都标「按发行版或条码对上」）。Meddle 仍待确认，原因写「资料库查不到这张的发行版或条码」：实测 MusicBrainz 确实没有这个条码。手机浅色、深色都已截图，console 无脚本错误。后端新增条码唯一 / 多作品 / 查不到 / 只有编号，以及短冷却等待的测试。
- **仍未覆盖**：MusicBrainz 查不到的副本（如这张 Meddle）仍要手动「是这张」确认一次，确认后记住。线上实际效果需部署后再看一次 Pink Floyd。
