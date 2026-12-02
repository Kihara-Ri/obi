# 2026-12-02 · 标出还没核对发行版的专辑

- **作者**：Claude
- **范围**：`web/src/components/UnverifiedTag/`（新）、`components/AlbumSummary.tsx`、`components/Cards.tsx`、`components/Cards.css`、`styles/album-summary.css`、`forms/DetailDrawer.tsx`、`core/lookup-handoff.ts`、`pages/LookupPage.tsx`、`pages/ShelfSummary.tsx`、`pages/ShelfSummary.css`、`pages/ShelfPage.tsx`、`pages/PendingReleases.tsx`、`core/shelf-records.ts`、文档

## 改了什么
用户想把还没核对发行信息的专辑标出来（2026-12-02 定案，三件都做）。「未核对」沿用原有判定 `releasePending`：没有绑定资料库发行版，也没有标为无资料，且不是已售或回收站。

1. 列表行信息尾部、卡片视图标签里加虚线框「未核对」（`UnverifiedTag`）。
2. 详情页「发行资料」行右侧显示同一标记，点它直接带着这张去查询页（新增 `queueConfirm` 交接），复用查询页原有的「待确认」流程：有条码按条码查，没有就按专辑名 + 艺人查，选中结果即绑定。核对过的照常进发行资料页。
3. 统计卡底部改为「N 张未核对版本 · 只看这些 ›」，点了就地筛出（`shelfFilter = 'pending'`），再点「显示全部」退出。

用词从「待确认版本」改为「未核对版本」，避免和艺人页的「? 待确认」（副本是否属于某部作品）混淆。

## 出现的问题
- 统计卡原来整行是跳去查询页的链接，改成筛选后，原本「去查询页」的入口只剩详情页逐张进入和查询页本身。
- 统计卡这一行放进 `Collapse` 后，原来的负左右边距会被 `collapse-inner` 的 `overflow:hidden` 裁掉。

## 怎么解决的
- 负边距挪到 `Collapse` 外层，并随展开 / 收起一起过渡。
- 筛选中最后一张核对完时自动退回「全部」，不会留下空列表。
- 曾考虑在上架分段里加第四段「未核对」，没有采用：手机工具条已经很挤，而且没有交易模块时那个分段不显示。

## 过渡检查
- 列表行 / 卡片的「未核对」标记：常驻在 `.unverified-slot`，is-on 切换宽度 grid 列 0fr↔1fr + 透明度 + 左边距同步过渡；核对后平滑收起，旁边内容顺势回位。
- 详情「发行资料」行右侧标记：同一组件常驻在行里，状态变化同样宽度过渡。
- 统计卡「N 张未核对版本」整行：`Collapse` + `useLatched`（收起时保留原数字），外层边距一起过渡；清零时平滑收起。
- 「只看这些 ›」↔「显示全部」：两段文字叠在同一个 grid 格子里交叉淡入淡出，宽度取较宽者，不跳。
- 统计卡行的选中底色：background-color 过渡。
- 上架分段在进入未核对筛选时无选中项：滑块 opacity 过渡淡出（原有）。
- 列表筛选后行的增删、换位：沿用库存页原有的 `useListFlip`。
- 列表行的整条信息行（从无到有 / 从有到无）：常驻在 `Collapse`（`.album-meta-wrap`）里，高度过渡；窄屏网格把 grid-area 移到外层。

## 可能带来的新问题
- 未核对的专辑很多时，列表里虚线标记会比较密。
- 已验证：typecheck、`npm --prefix web test`（219 项）、`tools/browser_acceptance.sh`、`tools/check_docs.py` 都通过。headless Chromium 手机 375×812 样本库实测：19 张里 18 张显示「未核对」；点统计卡就地筛到 18 张、上架分段无选中，再点回到 19 张；详情「发行资料 · 未核对」直接跳到查询页，显示「正在为「Ants From Up There」确认发行版」并开始查询；console 零报错。

## 关联
D-015 · `2026-12-01-container-motion-rule.md`
