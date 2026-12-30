# 2026-12-30 · 录入少点几下

- **作者**：另一工具开始，Claude 接手做完
- **范围**：网页 `forms/{revealInput,ListingForm,SaleForm,PurchaseForm,DetailDrawer,ReserveAlbums}`、`forms/record/`、`pages/LookupCard`、`ReleaseCandidateCard`；iOS `Entry/`、`Reserve/`、`Trade/`、`Detail/`、`BulkListingView`、`LookupAddRecordView`

## 改了什么

- 唯一版本直接展开；展开自定义渠道 / 平台、手动填写、封面网址时直接聚焦。
- 买入金额「待补」可点开补填；查询页读取资料可取消，读取中的添加页点取消直接关闭。
- 扫码没查到时聚焦输入框；用户已经点了别处则不抢焦点。

## 出现的问题

- 接手时没有日志，新增的浏览器验收没接进总脚本，也跑不通；三条旧验收仍在点已经展开的卡片，把它收起了。

## 怎么解决的

- 新验收单独用一份样本并自建一单委托，拦掉联网找封面；旧验收改为等待卡片出现。整套浏览器验收通过。

## 可能带来的新问题

- 自动弹键盘会遮住下方内容。
- 读取中的添加页现在可下拉关闭；此时还没有任何输入。

## 过渡检查

- 手动填写行改用 `Collapse`，先建立收起状态再展开。
- 其余展开沿用原有组件，只增加聚焦。

## 三端检查

- 网页：手机尺寸浏览器验收通过。
- iOS：构建和应用测试通过；各快捷操作未在模拟器逐项点过。
- 安卓：随网页走，等下一次正式版下发。
- 对照表：`ReleaseCandidateCard.tsx` 对应 iOS 的 `EntryCandidates.swift`，`ReleaseLookupSection.tsx` 对应 `RecordLookupSection.swift`，`CoverPanel.tsx` 对应 `EntryCoverPanel.swift`。
- 其余对照项不用另改：`RecordCorrectionForm.tsx`（网页在 `PurchaseForm.tsx` 做聚焦）、`ReserveDeposit.tsx`、`ReserveCatalogSearch.swift`、`SaleSheet.swift`（iOS 在 `SaleSummary.swift` 做聚焦）、`LookupCandidateRow.swift`（iOS 读取时的取消在 `LookupAddRecordView.swift`）。

## 关联

D-064
