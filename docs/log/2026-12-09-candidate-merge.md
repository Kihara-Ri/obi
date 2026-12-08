# 2026-12-09 · 查询结果合并重复版本、只差地区的一组合成组卡

- **作者**：Claude
- **范围**：`web/src/core/release-merge.ts`（新）、`core/release-flow.ts`；`forms/record/RegionGroup.tsx`（新，取代 `IndistinctOffer.tsx`）、`ReleaseLookupSection.tsx/.css`、`useReleaseLookup.ts`；`components/ReleaseCandidateCard/ReleaseSummary.tsx`；`tests/release-merge.test.mjs`（新）、`tests/helpers/compiled-sources.mjs`、`tests/browser/release-identification-acceptance.mjs`；`使用说明.md`、`docs/界面与功能定案.md`、REGISTRY、CHANGELOG

## 改了什么
用户截图：一个条码查出 8 个版本，状态行「找到 8 个版本，请选择 · 结果可能不全（Discogs：Discogs 暂时不可用）」、虚线入口和一段长提示，下面两张卡看起来完全一样（美国 1994-04 与 1994-04-05）。用户确认方案：
- 重复条目合并（`collapseSame`）：条码或编号至少一项相同，都写了的项全部一致（日期按精度）→ 一张卡，显示信息最全的一条、空项补齐、来源并进 alsoIn，标「已合并 N 条」。
- 只差地区 / 日期的一组（沿用 `indistinctGroup`）在列表里合成组卡，标「N 个地区」，展开「按同一版保存」/「能看出地区？选具体的一个」。
- 状态行数目按卡片算，附注只写没连上的资料库名（`failedNames`）。

## 出现的问题
- 一条信息少的候选可能同时与两组相容（没写地区，美国、加拿大各一组），随便并进一组会丢信息。
- 合并后 `alternateReleaseIds` 不能拿来记被合并的条目：服务端用它判断「未细分」，会改变地区处理。
- 展开后「另见」把同一资料库列了几遍（iTunes · MusicBrainz · iTunes）。

## 怎么解决的
- 信息多的先落位；一条只在恰好与一组相容时并入，否则独立成卡。被合并条目只进 alsoIn，不写 `alternateReleaseIds`；选卡绑定的就是显示的那条。
- 合并放在 `useReleaseLookup` 的请求结果处，列表、数目、状态一致。
- `ReleaseSummary` 的「另见」按资料库名去重。
- 放弃的方案：合并时以第一条为代表（信息可能不全）；组卡直接一键保存不展开（误点就丢了选具体地区的机会，且与其它卡交互不一致）。

## 可能带来的新问题
- 资料库里仅靠本地没比较的字段（如 MusicBrainz 消歧说明）区分的两条会被合成一张；要选另一条可在「来源」链接里查看，或改用唱片编号重查。
- 已验证：`npm --prefix web test`（265）、typecheck、build、`tools/browser_acceptance.sh` 全部通过；375px 深色用模拟的 8 条结果截图：列表 2 张卡、组卡展开、选具体地区展开。

## 过渡检查
- 组卡与普通卡同一套折叠（`rcc-collapse` 高度 + 淡入），展开后「选具体的一个」在 `Collapse` 里，箭头 `Chevron` 旋转；里面各地区卡片照常折叠。
- 状态行文字换句沿用 `lookup-in` 淡入；候选列表整体仍在 `Collapse` 里出现 / 收起。
- 减少动态效果：沿用 `Collapse` / 折叠卡片的降级。
