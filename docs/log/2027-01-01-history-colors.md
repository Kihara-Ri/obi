# 2027-01-01 · 流转记录跟随主题金色

## 问题与处理

原来的蓝色与应用主色不一致。时长线改用网页 accent-deep 和 iOS ObiInk.link，天数共用 accent-text 和 ObiInk.highlight。灰色连接线、时间比例和单据跳转不变。

## 风险

浅色卡片上直接使用金色小字对比度偏低，改用深色强调字。按主题色值计算，浅色与深色下天数和卡片的对比度分别约 13.9 和 11.2，线段约 4.2 和 9.1。

## 过渡检查

无容器变化。沿用原有抽屉、线段高度和撤销行展开过渡。history-interval-acceptance.mjs 同时检查主题色、线长与撤销行正反向变化。

## 三端检查

网页 HistoryTimeline.css 和 iOS CopyHistoryRow.swift 同步，HistoryTimeline.tsx 与 CopyHistoryPage.swift 的逻辑未调整。Android 沿用网页，待正式版下发。

已在 390 像素浅色、320 像素深色浏览器和指定 iPhone 18 Pro 模拟器独立样例中检查配色。配色改动时完整浏览器验收和 1020 项 Python 测试通过，ObiKit 通过，Keychain 用例跳过。样例未包含后续并行新增的上架和下架节点。
