# 2026-12-24 · iOS 其余编辑面板对齐网页手机版

- **作者**：Claude
- **范围**：`ios/Obi/` 的 Trade、Reserve、Flow、Entry、Detail、Shelf、Gallery、Artist、Components，`ios/ObiKit/Sources/` 的 ObiEntry、ObiFlow

## 改了什么

- 按 D-071 迁完剩余页面。编辑和交易类共用 `ObiPanelForm.swift`：标题在上，行组卡片居中，错误提示、取消和主按钮固定在底部。
- **交易**：修改销售费用、确认收货、退款退货、撤销售出、回滚受阻的售出单。
- **委托**：新委托、编辑条目、客户、选现有副本。作品搜索改在表单里进行，不再另开一页。
- **包裹**：打包、加入、编辑、签收、撤销、标签和上架。费用分摊预览由 `ShipmentAllocation.swift` 计算，入账仍以服务端为准。
- **添加专辑**：候选折叠卡、包装图标、购买渠道两层点选（`ShopGroups.swift` 移植 `shop-groups.ts`）、换封面与更正资料原地展开。编辑专辑、编辑买入和待确认买入共用。
- **发行资料**：身份、规格、曲目三块，编号、条码和刻码可复制。
- **小面板**：导出清单、展示组、确认艺人。
- 去掉 iOS 独有的「闲鱼同步的订单成交价以订单为准」提示，网页没有这一句。
- 标签和清单不再有单独的打印按钮，生成后直接弹系统分享面板，里面有打印。

## 出了什么问题

- 待确认买入点「核对入账」会按草稿的编号自动查，但输入框是空的。查询失败后点「重试」也没有反应。
- 导出清单的日期按 UTC 取，日本时间早上九点前会写成前一天。
- 展示组的拖动把手不显示。
- 首页「已排队」提示在深色下是一条纯黑色块。
- 「编辑买入信息」面板偏矮，新店铺输入框被底栏挡住一半。

## 怎么解决的

- 查询开始时把编号补到输入框，重试就有内容可查，与网页一致。
- 日期改用 `TradeRules.today()`，按本机时区。
- 编辑模式从分区移到整个列表。
- 提示行去掉系统底色。
- 买入面板的起始高度由 0.64 调到 0.86。

## 可能带来什么新问题

- 购买渠道只显示内置的店铺图标，没有接服务端识别的图标（`/api/shop-brands`），其他店铺显示首字。
- 面板一打开就占大半屏，内容少的几张底部留白较多。

## 过渡检查

- 面板进出：系统 sheet 动画，可跟手下拉。有改动时不能下拉，点「取消」先确认。
- 日历展开、候选折叠、包装、分店和新店铺输入框：`ObiFold` 与 `ledgerAnimation(value:)`，单独增减的行用显式动画。
- 日历展开时面板随内容升高，退款选「已发货」后「寄回运费」一行淡入，下方内容跟着移动。
- 检索中、失败、候选、已确认四种状态之间：`entryTransition()`。
- 展示组拖动：系统列表动画。
- 减少动态效果时以上均不位移。

## 三端检查

- iOS：向网页靠拢，改动如上。在模拟器里逐个打开核对，含深色，另用截图核对大字号。
- 网页：以现状为准，本次不用改。对照的文件是：
  - 交易 `SaleForm.tsx`、`SaleCostsForm.tsx`、`SalePrices.tsx`、`ConfirmForm.tsx`、`SaleDrawer.tsx`、`fields.tsx`、`Drawer.css`
  - 委托 `ReservationForms.tsx`、`ReservationOrderForm.tsx`、`ReserveAlbums.tsx`、`ReserveDeposit.tsx`、`ReserveFound.tsx`、`ReserveItemHead.tsx`、`PurchaseDrafts.tsx`
  - 包裹 `ShipForm.tsx`、`ShipmentEditForm.tsx`、`shipShared.tsx`、`LabelSheetForm.tsx`、`ShipmentCard.tsx`、`ListingForm.tsx`
  - 录入与详情 `RecordForm.tsx`、`RecordCorrectionForm.tsx`、`PurchaseForm.tsx`、`ReleaseLookupSection.tsx`、`CoverPanel.tsx`、`CopyCard.tsx`、`CopyField.tsx`、`ShopField.tsx`、`DetailDrawer.tsx`、`ReleasePage.tsx`、`Tracklist.tsx`
  - 小面板 `ExportListForm.tsx`、`ExportPrices.tsx`、`ShowcaseGroupForm.tsx`、`ArtistResolution.tsx`
  - 公共样式 `layout.css`、`Seg.css`
- 保留的差别：买入日期用系统日期控件，地区用系统菜单，展示组用拖动排序（网页是上移、下移按钮），导出的人工费分两行，添加专辑有缺项时点保存会跳到第一项。
- 安卓随网页走，不需要发版。

## 关联

D-071 · D-072 · D-066
