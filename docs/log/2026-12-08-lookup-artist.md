# 2026-12-08 · 查询页按艺人搜，和找专辑同一套

- **作者**：Claude
- **范围**：`web/src/pages/LookupText.tsx`（新）、`web/src/pages/LookupPage.tsx`、`web/src/pages/AlbumResults.tsx`（先专辑简介再看版本、读版本失败可重试）、`web/src/pages/LookupPage.css`、`web/src/forms/ReserveArtistWorks.tsx`（`list` 渲染参数）、`web/src/forms/ReserveAlbumSearch.tsx`、`web/src/core/reservations.ts`（`openArtistFirst`）、`web/tests/reserve-groups.test.mjs`、`web/tests/browser/lookup-artist-acceptance.mjs`（新）、`tools/browser_acceptance.sh`

## 改了什么
用户发来查询页搜「kate bush」的截图：列出一堆不相干的专辑，资料库繁忙时整页报「发行资料库暂时不可用」。要求「查询功能也做成和这里面找专辑的一样」。查询页的文字搜索改为与找专辑同一套：`/api/catalog/search` 与 `/api/catalog/artists` 一起查（`Promise.allSettled`），只有两边都失败才整页报错；名字正好是艺人就直接进 `ReserveArtistWorks` 按分类看作品，「其他结果」回到候选艺人和专辑。查询页仍保留看版本、以此入库：`ReserveArtistWorks` 加了可选的 `list` 渲染参数，查询页用它把每个分类的作品交给 `AlbumResults`。条码、编号查询不变。

用户随后问「之前的快速了解艺术家和专辑的信息到哪里去了」：查询页作品直接展开成版本列表，没有找专辑里那段专辑简介。改为 `AlbumResults` 展开时先放 `ReserveAlbumDetail`（评分、风格、维基百科简介、曲目、来源链接），下面一个「看版本、以此入库」按钮，点了才读版本列表；为库里那张确认版本（`confirming`）时仍直接列版本。试过在艺人头加「艺人资料」打开 `ArtistDrawer`，但它只认库里有的艺人，对没收过的艺人只显示「库内没有这位艺人的专辑」，放弃。

## 出现的问题
- 用真实数据试「kate bush」时没有直接进艺人：结果里有一张 Viva City 的翻唱合辑也叫「Kate Bush」，原来「有别人的同名专辑就不进艺人」的规则（为「Rust in Peace」这类专辑名设的）把它挡住了。找专辑里同样有这个问题。
- 进艺人后连续读作品页，MusicBrainz 随即限流，点开专辑读版本报「正忙」；这个错误没有重试，收起再展开虽会重新请求，但旧错误一直显示，成功了也看不到。

## 怎么解决的
- 规则抽成 `openArtistFirst(query, hits)` 放在 `core/reservations.ts`，两处共用：结果里有这位艺人自己的作品就进；否则有别人的同名专辑才先不进。加了单元测试（Rust in Peace / Kate Bush / The Cure / 空结果）。
- 查询结果行（`.ah-main`）继承了全站 `button` 的边框和底色，卡片里又套一层框（右侧两道边），展开后简介看起来在框外；清掉这两项。
- `AlbumResults` 读版本抽成 `load`，开始前清掉旧错误，错误旁边加「重试」。
- 放弃：把查询页整体换成找专辑的 `ReserveHit` 行（那样就没有版本列表和以此入库了）。

## 可能带来的新问题
- 查询页文字搜索每次多一个艺人请求，资料库繁忙时更容易碰到限流；艺人请求失败只影响「艺人」那块。
- 已验证：类型检查、web 单测（新增 `openArtistFirst`）、浏览器验收 `lookup-artist-acceptance.mjs`（手机视口：拦截资料库接口，专辑搜索 503 时直接进艺人、不整页报错，切单曲、点开先出专辑简介（评分、维基简介；版本列表此时不展开），点「看版本、以此入库」后读版本先 503 再重试、其他结果里有提示和重试，重试后专辑出来、提示消失），完整验收通过；用真实资料库在手机视口试过「kate bush」直接进作品（专辑 9、单曲 39、现场 5、精选 23）。

## 过渡检查
- 结果 ↔ 艺人作品：`TabPanel plain` 按 `['results','artist']` 顺序方向滑入滑出（与找专辑一致）。
- 作品分类切换：沿用 `ReserveArtistWorks` 里按分类换 key 的进场。
- 展开专辑：简介沿用 `ReserveAlbumDetail` 自带的 `reserve-fade` 淡入，简介展开走 max-height 过渡。
- 「看版本、以此入库」→ 读取中 → 版本列表 / 错误：新内容 `reserve-fade` 淡入（`.ah-versions>ul`、`.lookup-msg`）。
- 进度卡与结果之间沿用查询页原有的切换。

## 关联
2026-12-08-found-first.md
