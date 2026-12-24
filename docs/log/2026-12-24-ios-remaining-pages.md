# 2026-12-24 · iOS 艺人页、查询页、回收站和运输批次对齐网页

- **作者**：Claude
- **范围**：`ios/Obi/` 的 Artist、Lookup、Flow、Shelf、Components，`ios/Design/`

## 改了什么

- 逐页对照网页手机版，剩下差得明显的是这四页，原来都是系统列表的样子。
- **艺人页**：84 点头像或四张封面拼图、名字与摘要、三格收藏数字、风格胶囊。「⋯」从导航栏移到名字右边，在原处展开来源管理。作品用分类胶囊筛选，未收藏的变淡，已收藏、曾收藏、待确认三种标记样式不同。点开作品，待确认的副本单独一块。
- **查询页**：去掉输入框外面多出的一层卡片。最近查过改成胶囊，查询中是带资料库图标的进度卡，专辑和版本都是卡片。版本展开后有编号、条码、厂牌等信息，「复制资料」「复制为提问」并排。找专辑里搜艺人的部分共用同一套，一起变。
- **回收站**：汇总、搜索框、排序、列表与卡片切换，沿用库存的组件。每张直接有「恢复」，不用左滑。
- **运输批次**：去掉卡片外面多出的一层列表缩进。
- 新增公用的 `ObiCategoryBar`（横滑分类胶囊）和 `ObiBanner`（说明、进行中、提醒、出错）。提示底色从网页的 `accent-wash` 生成。
- 资料库图标从网页 `sourceIcons.ts` 导出，放在 `Source-*.imageset`。
- 组件对照表加 11 项。
- 各页残留的系统灰字、系统红和系统占位底色换成网页同名颜色（`ObiInk`）。
- 库存和回收站的列表分隔线左边不再顶到屏幕边，和网页一样两侧各留 16。
- 找专辑和委托里的搜索结果直接铺在面板上，不再切成几块深色框，每张之间一条细线。

## 出了什么问题

- 按艺人名搜索另一位艺人时，要先打开面板再输一遍名称。
- 艺人风格只显示前六个，要点「展开」，网页是全部换行显示。

## 怎么解决的

- 名称在来源管理里直接输，打开面板时带过去并开始找。
- 风格全部换行显示，删掉截断的函数和它的测试。

## 可能带来什么新问题

- 查询页的输入框随内容滚动，和网页一样，结果很长时要滚回顶部才能改词。
- 网页以后换资料库图标，iOS 要另外导出一次。

## 过渡检查

- 来源管理、别名、作品详情、关联其他副本、未关联副本的展开收起：`ledgerAnimation(value:)` 与 `ObiFold`，下方内容跟着移动。
- 选作品的提示条出现和消失：`entryTransition()`，目录同时滚到顶部。
- 作品筛选、分类切换：胶囊底色和列表行一起过渡，数字用数字滚动。
- 收藏标记变化、作品图从占位换成封面：淡入。
- 查询的最近查过、进度卡、结果、出错四种状态之间：`entryTransition()`。进度条按时间填充，减少动态效果时不动。
- 专辑卡、版本卡、简介展开：`ledgerAnimation(value:)`。
- 回收站切换列表和卡片：沿用 `ShelfFlip`，封面飞到新位置。恢复后该行淡出，汇总数字滚动。
- 找专辑的搜索结果增减、展开：`entryTransition()` 与 `ledgerAnimation(value:)`。
- 排序菜单：沿用 `ShelfOptionsLayer`。
- 减少动态效果时以上均不位移。

## 三端检查

- iOS：向网页靠拢，改动如上。
- 网页：以现状为准，本次不用改。对照的文件是：
  - 艺人 `ArtistHero.tsx`、`ArtistSource.tsx`、`ArtistCatalog.tsx`、`ArtistWorkItem.tsx`、`WorkBadge.tsx`、`WorkDetail.tsx`、`CopyList.tsx`、`ArtistAvatar.tsx`、`ArtistResolution.tsx`、`artists.css`
  - 查询 `LookupPage.tsx`、`LookupText.tsx`、`LookupCard.tsx`、`AlbumResults.tsx`、`PendingReleases.tsx`、`LookupProgress.tsx`、`ReleaseCandidateCard.tsx`、`ReserveArtistWorks.tsx`、`ReserveAlbumDetail.tsx`
  - 回收站 `ShelfPage.tsx`、`ShelfResults.tsx`、`Cards.tsx`
  - 运输批次 `ShipmentCard.tsx`、`ShipmentDrawer.tsx`
  - 找专辑的搜索结果 `ReserveAlbums.tsx`、`ReserveHit.tsx`、`Lightbox.tsx`：网页本来就直接铺在面板上，只改 iOS。
  - 只换文字或占位颜色的页面：`Activity.tsx`、`DetailDrawer.tsx`、`Cover.tsx`、`useArtExpand.ts`、`RecordCorrectionForm.tsx`、`ReserveArtRow.tsx`、`ExchangeInput.tsx`、`SaleCard.tsx`、`SalePrices.tsx`。iOS 原来用系统灰，换成 `tokens.css` 里已有的颜色，网页不用改。
  - `ShelfListedSeg.tsx`：iOS 只删掉没有调用的旧菜单，上架分段没有变。
- 保留的差别：确认艺人用弹出面板，查询页多一个「唱片店」入口，下拉刷新和左缘返回是系统手势。
- 安卓随网页走，不需要发版。
- 没有重做的页面：分享收件箱和待处理操作只有 iOS 有，网页没有可对照的样子，待处理操作只换了文字颜色。

## 关联

- D-071
- `docs/log/2026-12-24-ios-panels.md`
