# 2026-12-31 · iOS 震动反馈分档与补齐

- **作者**：Claude
- **范围**：iOS `ObiHaptics` 及各自绘控件

## 改了什么

- 三档：连续滑动逐格经过保持 selection；点选、展开收起、卡片按钮改为 light；底栏切换、翻面、删除和放弃改为 medium。
- 补上原来没有反馈的：展开收起、售出与在途卡片按钮、「更多」、重试、删除草稿 / 展示组、放弃修改 / 录入 / 操作。

## 出现的问题

- 有的操作没有震动，有的太轻。

## 怎么解决的

- 点选原来统一用 selection（系统最轻）。改档位，生成器常驻并 `prepare()`。
- 只在按钮动作里调用，不监听模型变化，同步和恢复状态不会乱震。

## 可能带来的新问题

- 强弱只能真机手感判断，模拟器不震动，尚未验证。
- 没有逐一覆盖全部按钮；系统控件（开关、菜单、弹窗按钮以外）沿用系统行为。

## 过渡检查

- 本次没有改布局或动画。

## 三端检查

- iOS：已改。
- 网页与安卓：只有扫码和长按照片显式震动，这次没有改。
- 以下网页对应文件不用改：改动只是在 iOS 按钮动作里补震动，网页按钮本来就不震。McpConnectionList.tsx、Activity.tsx、ArtistHero.tsx、Cover.tsx、RecordCorrectionForm.tsx、HistoryTimeline.tsx、HistoryPage.tsx、RecordForm.tsx、ShipmentCard.tsx、ShipmentEditForm.tsx、ShipmentStack.tsx、ShowcaseGroupForm.tsx、AlbumResults.tsx、LookupCard.tsx、Lightbox.tsx、ExportPrices.tsx。
