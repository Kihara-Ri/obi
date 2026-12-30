# 2026-12-30 · 同款库存数量与运输

- **作者**：Dot
- **范围**：iOS ObiShelf、ObiFlow、库存与运输组件；网页 stock-lots、库存、运输及详情组件。

## 改了什么
同款采购拥有相同批次标识和一致版本属性时，库存选择、打包摘要、运输批次以及编辑包裹按数量合并。选择数量直接换算为真实副本 ID，支持部分发出；运输内可展开逐张编号。没有自己的实拍时，可以显示明确同款的已有参考图片，跨库存或运输状态寻找来源；详情标明另一张副本的参考实拍，原图源和版本号保持不变。

## 出现的问题
原来的选择模式将同款强制展开；运输组件逐张铺开；照片读取只追踪当前副本，因此只上传一次后另一张没有图片。

## 怎么解决的
库存及运输组合共用显式 stock lot 与兼容版本判定；不同状态、价格、位置的库存选择不会合并，已知侧标等冲突也不混入。保留各张副本 ID、原图、交易与费用，不改服务器数据结构。MCP 上架照片仍使用目标副本的真实图片，避免把参考图误当成单张实物的证据。

## 过渡检查
数量选择使用原生菜单或选择控件；运输展开沿用原卡片折叠，独立编号继续可进入详情。数量不改变标题、金额对齐，单张仍使用原选择控件。

## 三端检查
- iOS：SwiftKit 同款/选择/包裹测试通过；联合模拟器构建通过。
- Web：类型检查、构建与同款业务测试通过；真实 Chromium 使用固定样本验证从一次核版到两张入库、补一张图片，数量 1 / 2 选择、金额与数量布局、创建包裹、展开两张独立编号以及无图副本详情显示同款参考实拍。
- Server：无需迁移或修改生产数据；包裹操作仍以独立副本 ID 提交并逐张分摊。

- 对照 `web/src/components/AlbumSummary.tsx`、`web/src/components/ShipmentStack/ShipmentStack.tsx`：网页同款聚合由 ShipmentCard/Cards 调用和 stock-lots 处理，通用摘要、封面叠组件无须额外逻辑。
- 对照 `ios/Obi/Shelf/ShelfLabels.swift`：数量选择及参考图由 ShelfRecordRow、ShelfRecordCard 处理，原标签样式不变。
- 对照 `ios/Obi/Browsing/CopyDetailView.swift`：共享参考图在 CopyDetailPhotos 中统一渲染，详情导航不变。
- 对照 `ios/Obi/Flow/ShipmentForms.swift`：运输表单的数据逻辑位于 ObiKit 的 ShipmentForms.swift，FlowPanel 使用更新后的数量选择。
- 对照 `ios/Obi/Browsing/InventoryView.swift`、`ios/Obi/Browsing/InventoryRows.swift`：库存同款数量由 InventorySelection 和 InventoryResultRows 等共享组件实现，外层组装无需修改。
- 对照 `ios/Obi/Flow/TrashView.swift`：回收站仍按实际副本恢复，不把同款运输数量选择应用于回收站。

## 可能带来的新问题
MCP 上架 package 不借用其他副本图片；若将来允许，需要明确标注来源并以源副本照片修订号签名，不混淆实物照片证据。

## 关联
2026-12-29-stock-lot-photo.md；2026-12-29-stock-quantity.md。
