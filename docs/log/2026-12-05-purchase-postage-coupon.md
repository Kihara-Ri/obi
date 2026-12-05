# 2026-12-05 · 买入运费与优惠，按实付折算成本

- **作者**：Claude
- **范围**：`domain.py`（`clean_record`、`cost`）、`server/export_csv.py`、`tests/test_ledger.py`；新增 `web/src/core/purchase.ts`；`core/album-types.ts`、`core/format.ts`、`forms/record/MoneySection.tsx` / `context.ts` / `buildPayload.ts` / `useCostPreview.ts`、`forms/PurchaseForm.tsx`、`forms/detail/ManagePage.tsx`、`forms/DetailDrawer.tsx`、`components/Cover.tsx`；文档 `界面与功能定案.md`、`REGISTRY.md`

## 改了什么
- 记录新增 `buyPostage`（买入运费）、`coupon`（优惠），与 `price` 同一币种，存两位小数，缺省 `0.00`；旧记录没有这两项按 0。
- 成本：实付 = 金额 + 运费 − 优惠，日元按买入日汇率折算，再加人民币「额外费用」。`actual`（实际人民币支出）仍优先。
- 校验：优惠不能超过金额 + 运费；买入金额待补时不能填运费或优惠。
- 表单（新增专辑、编辑买入信息）：买入金额下加「买入运费」「优惠」两行，单位随币种，切日元时三项一起取整；填了任一项，下方 `Collapse` 展开「实付 N 円」。改动运费 / 优惠与改金额一样清空 `actual`。
- 显示：库存列表、详情摘要的买入价改为实付（右侧折算本来就是实付口径）；管理页有运费 / 优惠时逐项列出并加「实付」行，折算挪到实付后。
- CSV 导出加「买入运费」「优惠」两列。

## 出现的问题
- `jpyCost`（列表 ≈ ¥）原本只按金额算，加了运费 / 优惠后会和成本对不上，所以列表数字一起改为实付。
- 样例库种子（`tools/seed_samples.py`）没加带运费 / 优惠的样例：改种子会牵动锁定的样例包与验收里的总成本断言，这次在临时样例库里手动验证。

## 怎么解决的
- 前后端各一处算法：服务端 `cost()`，前端 `core/purchase.ts` 的 `paidOf`；列表、详情、管理页、预览都调用它。
- `buildPayload.moneyChanged` 统一判断运费 / 优惠是否改过（日元按取整比较），`PurchaseForm` 与新增表单共用。

## 过渡检查
- 「实付」说明行：`Collapse` 高度 + 淡入展开 / 收起，文字经 `useLatched` 保留到收起结束；下面的买入日期、额外费用行顺势移动。
- 管理页新增的运费 / 优惠 / 实付行：打开时按数据静态渲染，不是运行时的出现 / 消失（保存后回到管理页随页面重绘）。
- 买入运费、优惠两行常驻，单位文字随币种同位替换。

## 可能带来的新问题
- 历史上有人把买入运费记在「额外费用」里，现在不会自动迁移，按原值保留，成本不变。
- 已验证：`tests.test_ledger` 新增 3 项（日元 / 人民币实付、缺省 0 与 actual 优先、校验）；全量 683 项通过。临时样例库 375 宽：Racing Mount Pleasant 2400 円 + 运费 300 − 优惠 200 → 实付 2,500 円，预览与保存后折合成本 ¥134.00（2500 × 4.70% + 16.50），列表显示「2,500 ≈ ¥117.5」，管理页四行齐全；新增专辑表单同样有两行。

## 关联
2026-12-05-ship-form-rows.md
