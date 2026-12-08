# 2026-12-08 · 导出清单：长标题折两行、没价写「询价」、页脚说明、改名「唱片一览」、状态与包装加图标

- **作者**：Claude
- **范围**：`web/src/core/price-list.ts`（`ListDoc.pending`、`footer`）、`web/src/core/list-canvas.ts`、`web/src/core/list-ink.ts`（新，从 list-canvas 拆出颜色与封面，另加 `wrapLines`）、`web/src/forms/ExportListForm.tsx/.css`、`web/tests/price-list.test.mjs`、`web/tests/helpers/compiled-sources.mjs`、`web/tests/browser/export-list-acceptance.mjs`、`web/src/pages/ShelfPage.tsx`（按钮名称）、`web/src/forms/list-icons.tsx`（新）、`web/src/core/list-photos.ts`（照片条从 list-canvas 挪来）

## 改了什么
用户让我评价导出在库专辑的功能，选了我推荐的三处改进：
1. 专辑名太长时折成两行（拉丁文在空格处断，中文按字断），两行还放不下才补「…」；折行的那一行高 17，排页时一起算。
2. 没有价格的专辑：库存清单（给买家看）写「询价」，委托清单照旧写「待定」。
3. 导出抽屉加「页脚说明」（最多 60 字，随改随存 `list-footer`），有说明时每页底部左边写说明、页码挪到右边；没填时照旧居中写页码。
4. 用户追加：段头右边的小字说明去掉（「可以立即发货」「正在运回…」「找到后再定价格」等，`ListSection.hint` 整个删掉），两种清单都只写段名和张数；库存清单标题由「专辑清单」改为「唱片一览」（用户在我给的候选里定的），文件名、导出抽屉标题、库存页按钮的无障碍名称一起改。
5. 用户问能否不显示价格：原有「显示售价」开关关掉即可（成本默认不显示），已导出确认清单上不写价格与合计，未改代码。
6. 用户追加（截图圈出段头圆点和「硬纸盒」）：说明状态时加图标，包装也沿用图标。首页张数统计和段头的彩色圆点换成图标，沿用应用里的同一套：国内现货 / 已到货 = 底栏「库存」、在途 / 已买到 = 底栏「在途」纸飞机、还在找 = 搜索放大镜；海外应用里没有现成图标，按底栏同样的 24 栅格、1.8 描边画了一个地球。图标用段的颜色。版本标签一行里包装名前加 `PackagingIcon`（浅灰），`ListRow.pkg` 从 `metaTokens` 取，包装名不再混在 meta 文字里。

## 出现的问题
`list-canvas.ts` 已经 200 行，加折行和页脚会超过上限。

## 怎么解决的
图标：画布不能直接画 React 元素，`forms/list-icons.tsx` 在离屏节点里用 `createRoot` + `flushSync` 渲染出 SVG，把 `currentColor` 换成要的颜色，当 data URL 图片读入（3 倍清晰度）。它要引用组件层的图标，core 不能往上引（分层测试拦住了），所以放在 forms，由 `ExportListForm` 把 `loadListIcons` 作为参数传给 `renderListPdf`。加图标后 list-canvas 又超 200 行，把照片条 `drawStrip` 挪到 `core/list-photos.ts`。
把颜色（`inkOf`）和封面读取（`loadCover`）拆到 `core/list-ink.ts`，折行 `wrapLines` 也放在那里（纯函数，可以单测）。标题折行在排页前按画布字体量一次，存起来给排页和画行共用。放弃：标题自动缩小字号塞进一行（小屏上更难认）。

## 可能带来的新问题
- 标题折两行的专辑一行变高，清单页数可能略增。
- 页脚说明太长时一行写不下，末尾省略（输入框限 60 字）。
- 已验证：`price-list.test.mjs`（询价 / 待定、页脚去空白、折行 4 种情况）、类型检查；`export-list-acceptance.mjs`（填页脚说明后随改随存、委托清单里还在；两种 PDF 导出正常），并人工看过折行、「询价」和页脚的页面图；加图标后重跑验收，看过库存清单首页 / 末页（三种状态图标、续页段头、硬纸盒 / 塑料盒 / 纸盒带托盘 / 对折纸套图标）和委托清单（已到货 / 已买到 / 还在找）。照片条只是挪文件，样例数据里没有实物照片，这次没在页面图上看到照片条。

## 过渡检查
- 「页脚说明」是抽屉里固定的一个输入框，不随开关显隐，不引起容器尺寸变化。
- 图标只画在 PDF 上，界面没有变化。
- 折行与页脚只影响 PDF 画面，不涉及界面容器。

## 关联
2026-12-08-export-lists.md
