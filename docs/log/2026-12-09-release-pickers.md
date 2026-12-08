# 2026-12-09 · 发行资料改用选择器

- **作者**：Claude
- **范围**：`web/src/core/release-fields.ts`（新）、`components/ReleasePickers/`（新）、`ReleaseMetadataFields`、`CopyField`；`forms/record/ReleaseDetails.tsx`、`CopyCard.tsx`；`tests/release-fields.test.mjs`、`tests/helpers/compiled-sources.mjs`；REGISTRY、CHANGELOG

## 改了什么
用户反馈「更正资料」里发行日期等都要手打字符，希望格式统一、尽量用选项和选择器，每种类型用最合适的方式。逐项定了控件：
- 发行日期：年 / 月 / 日三个下拉，月、日可「不详」；存 MusicBrainz 同款 `YYYY[-MM[-DD]]`，日超出当月天数截到月底。不用原生日期框，因为它表达不了「只有年份」。
- 版本说明：8 个常用标签多选 + 一行补充；英文别名（Reissue / Remastered / Promo / Limited Edition…）认成中文标签，统一用「、」连接。只有用户改动时才重写原文。
- 厂牌：开放集合，用 `Combobox`，建议取库里用过的厂牌（按次数排序），也能输入新名字。
- 介质：CD / 黑胶 / 其他 分段；选的介质与原文相同时不改写（保留 `12" Vinyl` 这类细节）。
- 碟数：步进 1–20。
- 地区：保持下拉，改成行内。内圈刻码是任意刻字，保留文本框（等宽字体、关拼写检查、自动大写）。
整组改成 `CopyField` 行，和「这一张」一致。

## 出现的问题
- 选填行原来也是「没值就默认展开、值变就收起」，放到更正资料里会一打开全部展开，且选完年份就收起、来不及选月份。
- 展开行里的下拉 / 组合框会被 `CopyField` 体的 `Collapse` 裁掉。
- 新单测找不到编译产物：测试编译入口列表要登记新模块。

## 怎么解决的
- `CopyField`：只有必选行默认展开、选定即收起；选填行默认收起，点开后保持展开直到再点。
- `CopyField` 体的 `Collapse` 加 `collapse-overflow`，展开动画结束后不再裁剪。
- `compiled-sources.mjs` 入口加 `core/release-fields.ts`。
- 放弃的方案：原生 `<input type=date>`（不能只填年份）；版本说明做成纯单选（实际常有多个描述并存）。

## 可能带来的新问题
- 版本说明被改动后会从英文变成中文标签；没改动的旧记录保持原文。
- 厂牌建议只来自本地库，第一次录某个厂牌仍需输入。
- 已验证：`npm --prefix web test`（261）、typecheck、build、`tools/browser_acceptance.sh` 全部通过；375px 深色截图检查了更正资料整组、标签选择、年份下拉展开、年月选定、厂牌下拉。

## 过渡检查
- 各行展开 / 收起：`CopyField` 的 `Collapse`（高度 + 淡入），右侧值换了 `key` 淡入，箭头旋转。
- 下拉 / 组合框浮层：沿用 `Dropdown` / `Combobox` 的 `menu-in` / 退出动画；日期下拉选中后标签 `dd-label-in` 淡入。
- 标签选中：`.chip` 背景、边框、文字色 `--dur` 过渡。
- 碟数：数字换新 `rp-num` 淡入上移；按钮禁用透明度过渡。减少动态效果时数字只淡入。
