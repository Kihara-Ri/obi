# 2026-12-24 · 售出单的定金、尾款日、发货状态与合并发货

- **作者**：Claude
- **范围**：`domain_sale_progress.py`、`storage.py`、`server/mcp_*.py`、`web/src/core/sale-progress.ts`、`web/src/forms/`、`web/src/pages/{SaleCard,ShippingPage}.tsx`、`ios/ObiKit/Sources/ObiTrade/`、`ios/Obi/Trade/`

## 改了什么

- 销售单加可选字段：已收定金、尾款日、收到尾款日、是否待发货、发货日、归属客户、合并编号。规则见 D-075。
- 卡片徽标和主按钮按「等尾款 → 待发货 → 已发出」变化。7 天提醒从发货日算，等尾款的到约定日才提醒。统计按阶段写笔数，加待收尾款。
- 「⋯」加「定金与发货」。记录售出时可直接填。发货和委托交付时可带上同一位客户其余待发的交易，运费按张数分。
- MCP `manage_sale` 加 `terms`、`pay_balance`、`ship`。

## 出了什么问题

- 用户反馈：收了定金、约好日期付尾款的预定，和要等着一起寄的专辑，都被当成已寄出，按售出日催收货。
- 交付时合并发货，到手预览把整包运费都算在这一单上，和保存后的结果不一致。

- iOS 卡片把定金排成两行大字，和网页的一行不一致。应用单元测试仍按旧的操作列表核对，失败 1 项。

## 怎么解决的

- 进度不占用交易状态，旧单没有这些字段就按已发出处理，不迁移。
- 合并发货在一个事务里完成。预览改为只算这一单分到的运费，网页和 iOS 同口径。
- iOS 定金行改成与网页同一句，生成器登记 `accent-text`（`ObiInk.highlight`）。单元测试的操作列表补上 `terms`。

- 合入主分支的分包重构时，新的分层测试拦下了 `domain_sale_progress.py` 对 `domain` 的引用。改为直接引用 `domain_accounting` 和 `domain_common`，并登记到 `tools/runtime.json`，否则安装包会缺这个模块。

## 可能带来什么新问题

- 一笔交易只有一个订单号，定金和尾款分两个订单时，另一个只能写在备注里。
- 已有的预定要手动在「定金与发货」里补标。
- 日元交易不记定金，也不能在交付时合并发货。

## 过渡检查

- 表单里随选择增减的行走 `Collapse`。手机宽度逐帧量过：填定金后尾款日出现 144→190，改成已发货 190→144，中间无跳变。
- 去掉定金后卡片 237→219 连续变矮（`useAmountTransition`）。统计说明用同一做法。
- 主按钮文字直接替换，按钮行高度不变。
- iOS 行的增减用 `withAnimation(LedgerMotion.layout)` 加 `entryTransition()`，卡片和统计随 `ledgerAnimation`。

## 三端检查

- 网页与 iOS 同时改：卡片、统计、「定金与发货」「收到尾款」「发货」、记录售出和委托交付。请求逐字节比对（`SaleProgressTests.swift`）。
- 网页看过手机宽度的浅色和深色，走通等尾款、收尾款、待合并发货、交付时一起发出。
- iOS：ObiKit 和应用单元测试（109 项）通过。模拟器用固定样本看过浅色的卡片、统计、「收到尾款」「定金与发货」「发货」，以及深色的卡片和委托交付。交付时勾选一起发，排队的请求带 `shipWith` 和整包运费。样本离线，不出预估，运费分摊由单元测试核对。
- 只改一边的文件：
  - `ios/Obi/Components/ObiChips.swift` 给日期块加「可以不填」。`web/src/forms/fields.tsx` 不用改，网页的尾款日用自带清除的日期输入框，在 `SaleProgressRows.tsx`。
  - `ios/Obi/Components/WebDesign.swift` 由生成器补出 `accent-text`。该颜色在 `web/src/styles/tokens.css` 里早已有，不用改。
  - `ios/Obi/Trade/SaleConfirmationSheet.swift` 加「收到尾款」。网页的同一表单在 `SaleProgressForm.tsx`，`web/src/forms/ConfirmForm.tsx` 不用改。
- 安卓随网页走，下次正式版下发。

## 关联
D-075
