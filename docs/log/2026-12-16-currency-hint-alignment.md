# 折算金额与输入数字对齐

之前提示贴着整行右边缘，容易看成币种按钮的说明。共用金额控件把数字和提示排在同一列，币种保留在首行。汇率、金额和保存逻辑不变。窄列的长提示可能换行，允许向下扩展。

## 过渡检查

inline-currency-acceptance.mjs 从售出中进入修改费用。320、375、390 宽下，1000 与 ≈ 41.40 元的右边缘误差均为 0，提示与分段水平间隔 6px。Collapse 展开高度 0 → 15.34 → 16.5，收起 16.5 → 1.14 → 0，减少动态效果下立即到位。保存并回读 41.40 元。

## 三端检查

网页 fields.tsx 的 AmountInput 与 ExchangeInput.css 共用网格，ExchangeInput.tsx 的 CurrencySeg 行为保持不变。iOS ExchangeButton.swift 的 ExchangeAmount 使用 Grid 同列对齐，沿用 ledgerAnimation 与 entryTransition。指定 iPhone 18 Pro 模拟器跑测试，未做真机视觉验收。安卓随网页，待正式版下发。
