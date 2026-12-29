# 2026-12-29 · 运输批次内自动定位当前唱片

- **作者**：Dot
- **范围**：流转记录 → 运输批次，Web 与 iOS。

## 改了什么
从专辑的流转记录传递准确副本 ID，运输详情打开时展开整批。页面进入完成后将目标行滚至可见区域，显示「当前唱片」、主色提示和短暂高亮，随后淡为常驻柔和描边。普通运输页与其他入口不改变。
同名、同版本的多个副本也只匹配该副本 ID，不按名称猜；缺少对应副本不滚动。只定位一次，返回页面、同步刷新不能把用户拽回原位置。

## 出现的问题
此前单据导航只带运输批次 ID，页面无法知道入口是哪一张唱片。浏览器红测能进入运输批次，但没有目标标记且没有自动定位。

## 怎么解决的
Web 等抽屉真实推入动画完成，只滚动抽屉正文，不动背后的库存；用户在滚动前手动操作则取消自动滚动。iOS 统一类型化路由附带副本 ID，使用 ScrollViewReader 原生滚动，保留原批次顺序、所有操作及返回路径。

## 过渡检查
目标行及「当前唱片」标签在首次布局时即确定尺寸，后续不增删任何容器，不导致其它行弹跳。Web 等推入动画结束后原生平滑滚动，并用 1.8 秒背景与内描边过渡。iOS 系统页面推入后用原生 smooth 滚动，背景和内描边淡为常态。减少动态效果则不执行滚动动画和脉冲；正常返回时保持滚动位置。

## 三端检查
- Web：HistoryPage.tsx、ShipmentDrawer.tsx、ShipmentCard.tsx 与 shipments.css。保留 HistoryTimeline.tsx、ShipmentStack.tsx 和 ShipmentStack.css 的原卡片结构、开合和导航；目标标记只在详情页出现。
- iOS：CopyHistoryPage.swift、CopyDetailView.swift、RouteLink.swift、ShipmentCardView.swift、ShipmentStack.swift。对应 DetailDrawer.tsx 不改，HistoryPage.tsx 负责进入批次。
- 两端都通过精确副本 ID 定位，不改 AlbumSummary.tsx / OrderAlbum.swift 的共用行业务接口。
- Android：WebView 随网页更新，正式版再发外壳。

## 可能带来的新问题
极短批次或首末行无法强行居中时，以滚动范围内可见为准。缺少副本则保留批次完整内容，不滚动、不标错。

## 关联
D-078 · docs/界面与功能定案.md
