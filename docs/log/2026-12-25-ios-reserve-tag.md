# 2026-12-25 · iOS 补上已预定标签，「定金与发货」露到售出单上

- **作者**：Claude
- **范围**：`ios/ObiKit/Sources/ObiReserve/ReserveHold.swift`、`ios/Obi/Components/ReserveTag.swift`、`ios/Obi/Shelf/`、`ios/Obi/Browsing/CopyDetailView.swift`、`ios/Obi/Trade/{SaleCard,SaleMore,SaleProgressSheet}.swift`、`web/src/pages/SaleCard.tsx`、`web/src/styles/sales.css`

## 改了什么

- iOS 库存列表、封面网格和专辑详情显示「已预定 · 客户」和「定金已结 / 定金未结」。
- 「定金与发货」从售出单的「⋯」移到金额那一行的右侧，网页和 iOS 同时改。

## 出了什么问题

- iOS 从没做过预定标签，只在批量上架时用到同一份判断。对照表里也没有登记 `ReserveTag.tsx`，生成器查不出来。
- 「定金与发货」收在「⋯」里，用户找不到，以为 iOS 没有这个功能。

## 怎么解决的

- 预定按副本 ID 在库存页缓存里算一次，各行从环境取自己的那条，滚动时不重复读整份委托。
- `ReserveTag` 登记进 `ios/Design/components.json`。
- 新增 `holdsNameTheCustomerAndWhetherDepositIsPaid`：逐张定金、旧版整次定金、已抵扣和未入库。

## 可能带来什么新问题

- 客户名很长时标签会折成两行。
- 旧的售出单仍要手动点进去补标。

## 过渡检查

- iOS 标签出现或消失：淡入淡出，行高随 `ledgerAnimation(value: hold)` 移动。
- 「定金与发货」只在售出中显示，随卡片的原有过渡出现，不改变操作行高度。
- 网页：入口与费用说明同一行，卡片高度仍由 `useAmountTransition` 过渡。

## 三端检查

- iOS：对照 `ReserveTag.tsx`、`Cards.tsx`、`DetailDrawer.tsx`、`SaleCard.tsx`。网页早有预定标签，`ReserveTag.tsx`、`Cards.tsx`、`DetailDrawer.tsx` 不用改。
- 网页：`SaleCard.tsx`、`sales.css` 改入口位置。
- 网页不用改：`SaleProgressForm.tsx` 的表单内容没变，只是入口移了位置；iOS 的 `SaleProgressSheet.swift` 只删掉不再需要的回调。
- 安卓：随网页走，下次正式发版生效。

## 关联

- D-075
