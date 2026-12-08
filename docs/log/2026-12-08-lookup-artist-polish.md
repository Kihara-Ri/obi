# 2026-12-08 · 查询页艺人头像、间距与专辑详情展开动画

- **作者**：Claude
- **范围**：`web/src/components/ArtistAvatar/`（新）、`ArtistHero`；`forms/ReserveArtistWorks.tsx`、`forms/ReserveAlbumDetail.{tsx,css}`；`pages/AlbumResults.tsx`、`pages/LookupPage.css`、`pages/ReservationsPage.css`；`web/tests/browser/lookup-artist-acceptance.mjs`；文档

## 改了什么
用户手机截图（查询 the kills）：艺人只有首字占位；艺人头、分类胶囊、第一张专辑卡上下贴在一起；专辑点开 / 收起没有过渡。三处都改：头像用前 4 张专辑封面拼，三段之间留 12 / 16 / 14px，专辑卡及其中各段一律走 `Collapse`。

## 出现的问题
- 没有艺人照片来源（MusicBrainz 不给图）。艺人页 `ArtistHero` 早就用收藏封面拼头像，查询页的艺人头却还是首字，两处各写一套。
- 专辑卡展开是 `{open ? … : null}` 直接挂载；详情里评分、简介、曲目各自异步到达，每到一块高度就跳一下；「看版本」按钮 → 读取中 → 版本列表也是直接换。
- `.reserve-detail` 用 flex `gap`：把段落包进 `Collapse` 后，收起的段落仍占一份 gap。

## 怎么解决的
- 抽出 `ArtistAvatar`（封面列表 → 2×2 / 单张 / 首字，读不出的剔除，读到后淡入），`ArtistHero` 与 `ReserveArtistWorks` 共用；查询页的候选艺人列表没有作品数据，仍是首字。
- `AlbumResults`：第一次展开才挂载详情（才去读简介），之后整张详情放在 `Collapse` 里带内容收起；按钮、读取中、错误（`useLatched` 保留文字）、无版本、版本列表、多出的版本、「还有 N 个版本」各自一个 `Collapse`。`ul` 里不再夹 `div`。
- `ReserveAlbumDetail`：标签、简介、读取中、曲目、错误各包一个 `Collapse`；段间距从 `gap` 改到段落自己的下边距。
- 放弃的方案：给展开卡测量高度做 max-height 过渡（要量高度、内容异步变化还会再跳）；`Collapse` 的 0fr ↔ 1fr 不用测量。

## 可能带来的新问题
- 头像封面依赖 `/api/artists/artwork/<mbid>`，资料库慢时会先显示首字、几张封面陆续淡入，2×2 可能从单张变成拼图（框尺寸不变）。
- 已验证：`npm --prefix web test`、typecheck、build、`lookup-artist-acceptance`（加了头像与收起断言），375px 实网截图。

## 过渡检查
- 专辑卡展开 / 收起：`Collapse`（0fr ↔ 1fr + 淡入淡出，`--dur-slow` / `--dur`），收起时内容保留到收完。
- 详情各段（标签、简介、读取中、曲目、错误）及版本区各状态、「还有 N 个版本」：各自 `Collapse`。
- 简介「展开 / 收起」：原有 max-height 过渡（`--dur-slow`），未改。
- 艺人头像：框尺寸固定；封面读到后 opacity 淡入（`--dur-slow`），读不出的剔除换下一张。
- 分类胶囊切换：原有底色过渡与列表 `reserve-fade` 淡入，未改。
