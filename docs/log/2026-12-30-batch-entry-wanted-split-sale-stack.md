# 2026-12-30 · 批量录入顺手化、想要与委托分开、委托进度重排、售出包裹折叠

- **作者**：Claude
- **范围**：网页 `forms/BatchPurchaseForm.tsx`、`pages/{ReservationsPage,ReservationCard,SaleCard,MorePage,cardFly}`、`App.tsx`、`components/AppNav.tsx`、`core/modules.ts`；iOS `Entry/{BatchOrderSection,BatchPurchaseView,EntryShopField,EntryPurchaseSection}.swift`、`Flow/ShipmentStack.swift`、`Trade/SaleCard.swift`、`Reserve/`、`Components/More*.swift`、`BatchPurchase.swift`、`ReservePresentation.swift`

## 改了什么

- 批量采购与单张录入用同一套输入：渠道店铺快捷块、金额点一下直接覆盖、円 / 元切换、运费等默认 0 只作占位；记住上次的币种和入库位置。
- 「找专辑」的两个页签拆成「想要」（新地址 `#wanted`）和「委托」两个入口。
- 委托批次块去掉「19/31」和长句，改为进度条配「已交付 / 已找到 / 待找」图例，下面一行定金。
- 售出中、发货阶段且多于一张的包裹默认收起为叠放封面，与运输批次相同。

## 出现的问题

- 用户反馈：批量表单难填；两个功能挤在一个入口里；进度条和「已抵扣」看不懂；多张的售出包裹占满屏幕。
- 网页单元测试有一项失败：`components/Cards.css` 的 `.lot-picker select` 字号 12px。改动前就有，本次没有动它。

## 怎么解决的

- 复用单张录入的渠道和金额控件，`EntryShopField` 改为传值和回调。
- `ShipmentStack` 改为接收任意内容，售出卡片复用。
- 定金有抵扣时写「定金剩 X / 共 Y」，否则只写「定金 X」。

## 可能带来的新问题

- 依赖 `#reserve` 打开想要列表的旧入口现在只会看到委托。
- 收起的售出包裹看不到单张利润，要点开。
- 批量的买入日期仍是系统日期控件，没有点选即收起。

## 过渡检查

- 整单金额的币种切换和渠道选择沿用单张录入控件的过渡。
- 售出包裹展开 / 收起沿用 `ShipmentStack` 的动画，含减少动态效果。
- 委托图例与定金行只改内容，不新增出现或消失的容器。
- 两个入口是独立页面，走原有的页面与导航转场；标题处的页签已移除。

## 三端检查

- 网页：类型检查、构建和手机尺寸浏览器验收通过。
- iOS：构建与 ObiKit 测试通过；模拟器看过批量表单、售出包裹开合、两个入口和委托块。批量单张价格、iOS 想要页内页、有抵扣时的定金文字未在模拟器核对。
- 对照表：`ShipmentStack.tsx` 无需改（本来就接收任意内容）；`ShopField.tsx` 已支持传值，`EntryShopField.swift` 只改接口；`PurchaseForm.tsx` 不用改，`EntryPurchaseSection.swift` 只跟随接口。
- `App.tsx` 加 `#wanted` 路由，iOS 对应在 `MorePages.swift`，`LedgerTabs.swift` 不用改；`AppNav.tsx` 改导航项，iOS 的底栏在「更多」下高亮已成立，`MobileDock.swift` 不用改。
- 安卓：随网页走，等下一次正式版下发（D-022/D-023）。

## 关联

D-068
