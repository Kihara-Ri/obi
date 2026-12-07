# 2026-12-07 · 找专辑：每位艺人都分开

- **作者**：Claude
- **范围**：前端 `forms/ReserveGroups.tsx`；`CHANGELOG.md`、`docs/界面与功能定案.md`。

## 为什么改
- 用户（合成铝哥的委托截图：Megadeth、Kraftwerk、Smashing Pumpkins、Aerosmith、Metallica 各一张，夹在 Guns N' Roses、Enigma 两组之间）：这里好像没有把专辑按照艺术家分开。

## 原因
- `ArtistGroups` 只给两张以上的艺人加标头。只一张的艺人虽然也排好了，但没有标头，看上去和上一组连在一起，不像分开了。另外没写艺人的条目也没有标头，会像是上一位艺人的专辑。

## 改了什么
- 列表不止一张时，每位艺人组前都有「人像 · 艺人名」标头，两张以上再带张数徽标；组内说明行都省掉艺人。
- 没写艺人的条目合成最后一组「未写艺人」（之前各自成组、夹在中间）。
- 列表只有一张（如新委托刚选一张）时不加标头。

## 过渡检查
- 标头仍是 `Collapse`：列表从 1 张变 2 张时各组标头展开，回到 1 张时收起；删到某位艺人没有专辑时，标头随那一组离开。
- 条目增删、找到、交付沿用 `useListFlip` / `Grow` 的原有动画。

## 验证
- `npm --prefix web run typecheck`、`npm --prefix web run build`、`npm --prefix web test`。
- 375 宽临时实例：小林 12/05 委托依次是「My Bloody Valentine · Loveless」「BORIS · PINK」「未写艺人 2 · Ys、某张冷门专辑」；12/07 委托各艺人（High Rise Robots、Megadeth 3、Pink Floyd 2、Cocteau Twins）都有标头。
