# 2026-12-07 · 预定条目表单：一张专辑只显示一次，字段改行式分组

- **作者**：Claude
- **范围**：前端新增 `forms/ReserveItemHead.tsx`，改 `forms/ReservationForms.tsx`（`ItemForm`）、`pages/ReservationsPage.css`；`CHANGELOG.md`、`使用说明.md`、`docs/界面与功能定案.md`、`web/src/components/REGISTRY.md`。

## 为什么改
- 用户（截图：已找到的 Use Your Illusion I）：把这个界面的显示方式优化；已经找到的专辑上面还重复显示了旧的信息；下面全用一整行的框太丑了。

## 改了什么
- 头部 `ReserveItemHead`：72px 封面 + 标题 + 艺人 + 小标签。待找时是要找的那张（艺人 · 年份、「待找 / 想要」、搜到的带「到手扫码」）；已找到 / 已入手 / 已交付时直接换成库里那份副本（封面、艺人、版本标签、成本，绿色描边「已找到」），去掉原来的「已找到」小节和 `AlbumLine`，不再重复。关联副本不在库里时一行提示。
- 字段改 `.row-group`（与买入信息、记录售出同一套）：专辑名 / 艺人只在待找时显示（已找到以库里那份为准，保存时原值不变）；版本要求；定金（`AmountInput`，单位元，留空＝未定，已交付时 label 写「定金 · 已抵扣」）；备注（`textarea`，`field-sizing:content` 随内容长高，最多约 5 行）。
- 保存的字段与动作不变。

## 过渡检查
- 头部、行组随抽屉一起出现，没有新增出现 / 消失的容器；专辑名 / 艺人两行按条目状态在打开时就定好，打开期间不会增减。
- 备注行随文字长高是输入本身的尺寸变化（同原 TextareaField），手机上仍由全局的文字编辑面板接管输入。
- 「不是这张」回到待找后抽屉关闭、列表走原有 `useListFlip`。

## 验证
- `npm --prefix web run typecheck`、`npm --prefix web run build`、`npm --prefix web test`。
- 375 宽临时实例：Loveless（已找到，关联 Wish You Were Here，定金 ¥20）浅色、深色下头部只一份专辑（日版·带侧标、标准塑料盒、¥18.05、已找到），下面三行版本要求 / 定金 20.00 元 / 备注；输入两行备注后行随之长高。待找的 Rust in Peace 显示「待找」「到手扫码」，行组含专辑名、艺人。
