# 统一行内币种输入

固定记账单位的金额曾单独打开换币弹窗，与打包运输的交互不一致。现在买入、运输、售出、改价改费、退款、定金和导出定价共用分段控件。修改销售费用与记录售出共用金额行，去掉重复的单位标签。相同功能必须共用组件，写入界面定案和组件注册表，并用 currency-reuse.test.mjs 检查。

保留原单据的记账约束。换币字段保留编辑中的输入金额，行下显示实际折算结果。销售费用编辑优先使用原单据报价。网页在缺少报价时拦截提交，iOS 取不到报价时回到原单位。原币原文只保留在当前表单，重开显示记账值。日元及清单整数价格仍有舍入差异。

## 过渡检查

- 固定样本通过售出中 → 修改费用进入，inline-currency-acceptance.mjs 核对币种分段、无弹窗、汇率失败及保存回读。币种滑块复用 Seg，折算提示复用 Collapse，推开下方金额行。高度展开 0 → 15.34 → 16.5，收起 16.5 → 1.14 → 0。开启减少动态效果后直接到位。320 和 390 宽无横向溢出。
- export-list-acceptance.mjs 在每张利润原输入框切换日元，报价 4.50 下输入 1500 円，整数利润记为 68 元。future-shipment-acceptance.mjs 覆盖包裹三项独立切换与待折算。
- SwiftUI 使用 CurrencySeg、ledgerAnimation 和 entryTransition，原弹窗移除。

## 三端检查

- 网页由 MoneyRow 和 AmountInput 复用 CurrencySeg，iOS 各金额行复用 ExchangeAmount 和 CurrencySeg。SaleForm.tsx、SaleCostsForm.tsx 对应 SaleSheet.swift、SaleCostsSheet.swift 和 TradeFields.swift。ShipmentFields.swift 与 shipShared.tsx 使用相同分段。导出清单共用 StockExport.swift 和 CustomerList.swift，网页 ExportListForm.tsx 和 ExportPrices.tsx 通过 AmountInput 继承，无需单独修改。
- iOS 在指定 iPhone 18 Pro 模拟器跑测试，未做真机验收。安卓随网页，待正式版下发。
