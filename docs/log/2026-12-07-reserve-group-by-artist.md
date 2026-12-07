# 2026-12-07 · 找专辑按艺人自动整理

- **作者**：Claude
- **范围**：
  - 前端：`core/reservations.ts`（`bareName`、`byArtist`）；新增 `forms/ReserveGroups.tsx`（`ArtistGroups`）；改 `pages/ReservationCard.tsx`、`pages/WantedList.tsx`、`forms/ReserveAlbums.tsx`、`forms/ReserveDeposit.tsx`、`forms/ReserveAlbumSearch.tsx`（`bare` 改用共享的 `bareName`）、`pages/ReservationsPage.css`。
  - 测试：新增 `web/tests/reserve-groups.test.mjs`，`tests/helpers/compiled-sources.mjs` 编译入口加 `core/reservations.ts`。
  - 文档：`CHANGELOG.md`、`使用说明.md`、`docs/界面与功能定案.md`、`web/src/components/REGISTRY.md`。

## 为什么改
- 用户：还要能自动整理，同一个艺术家的放在一起。

## 改了什么
- `byArtist(items)`：按艺人分组，组按艺人第一次出现的先后、组内保持原顺序；艺人名比较忽略大小写、多余空格、开头 The（与搜索里判断同名艺人同一个 `bareName`）；没写艺人的各自成组。只排显示顺序，不改服务端存的条目顺序，以后加进来的同一艺人专辑自动归进组。
- `ArtistGroups`：在 `<ul>` 里按组渲染，同艺人 ≥2 张时组前一行「人像图标 · 艺人名 · 张数徽标」，组内各行说明行不再写艺人；单张的组没有标头。
- 用在：客户卡片每次委托的条目、想要清单（待找与已入手两段）、新委托 / 添加专辑的已选列表、编辑委托的每张定金。

## 过渡检查
- 组标头：始终渲染一个 `li`，里面的内容包在 `Collapse` 里，组内张数从 1 变 2 时展开、回到 1 时收起（高度过渡），不是瞬间出现。
- 已选列表：新选的一张插到同艺人组里，沿用 `Grow`（下一帧展开）；移除沿用先收起再卸载。key 不变，已有行不重挂载。
- 客户卡片：保存后列表沿用原有更新方式；新加的条目出现在所属艺人组内。

## 验证
- `npm --prefix web run typecheck`、`npm --prefix web test`（234 项，含新增分组测试：Megadeth / megadeth 归一组、The Cure 与 Cure 归一组、组按首次出现、没写艺人的各自成组）。
- 375 宽临时实例：给小林 12/07 委托搜「megadeth」选 Peace Sells 和 Countdown to Extinction，已选列表出现「Megadeth 2」标头、两行只写年份；保存后卡片里「Rust in Peace（High Rise Robots）」单独一行，下面「Megadeth 3」组：Rust in Peace: Live、Peace Sells、Countdown to Extinction。
