# 2026-12-05 · 打包运输 / 编辑包裹改用行组，运费与打包费同一币种

- **作者**：Claude
- **范围**：`web/src/forms/shipShared.tsx`、`ShipForm.tsx`、`ShipmentEditForm.tsx`、`fields.tsx` / `fields.css`、`components/REGISTRY.md`

## 改了什么
- 两张表单的费用部分换成与「记录售出」一致的 `.row-group`：运输方式（下拉）→ 发货日期（今天 / 昨天 / 选日期）→ 运费（右侧「円｜元」切换，作用于整组）→ 打包费（单位随币种）。共用组件 `ShipMoneyRows`，折算说明行为 `ShipCostLine`。
- 打包运输默认日元，提交时记住所选币种（`prefs` 键 `shipCurrency`），下次沿用。切换币种时日元金额取整。
- 删除不再使用的 `MoneyField` 与 `.amount-group` 样式。

## 出现的问题
- 原表单引用的 `.money-block` / `.money-row` 样式早已删除，导致错位（用户截图）。
- 行组默认 `overflow:hidden`，运输方式下拉菜单被裁掉。
- 改为 `overflow:visible` 后，「选日期」芯片里的隐形 `input[type=date]` 有固有最小宽度（144px），撑出行组，打开下拉时 `scrollIntoView` 把整个抽屉横向滚了 38px。
- 备注标签贴着折算说明行。

## 怎么解决的
- 运输行组加 `.ship-rows`：`overflow:visible`，首末行自带圆角。
- 隐形日期输入加 `min-width:0;max-width:100%`，其所在芯片 `overflow:hidden`。
- 备注字段加 `form-section` 间距。

## 过渡检查
- 折算说明行（仅日元时出现）：`Collapse` 展开 / 收起，文字用 `useLatched` 保留到收起结束。
- 运输方式下拉：沿用 `Dropdown` 既有的 `menu-in` / `menu-out` 动画。
- 円｜元切换：`Seg` 滑块既有过渡；单位文字为同位替换，不改变容器尺寸。
- 其余为静态布局变更，无运行时出现 / 消失。

## 可能带来的新问题
- `#panel label.chip{overflow:hidden}` 作用于所有日期芯片；芯片本身只含文字与隐形输入，实测记录售出的日期芯片不受影响。
- 已验证：样例库 375 宽下打包运输默认日元、换算行随切换收起，编辑包裹布局正常，下拉菜单完整显示且抽屉 `scrollLeft` 为 0。

## 关联
无
