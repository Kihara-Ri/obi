# 2026-12-09 · 编辑专辑抽屉重新设计

- **作者**：Claude
- **范围**：`web/src/components/CopyField/`（新）、`CopyEditionFields`、`ReleaseMetadataFields`、`ReleaseCandidateCard`、`ui/Collapse/Collapse.css`；`forms/RecordForm.tsx`、`fields.css`、`forms/record/`（`PhotoEntry`、`CoverPanel`、`CopyCard`、`ReleaseDetails`、`ReleaseLookupSection`）；`styles/photos.css`；`tests/browser/release-identification-acceptance.mjs`；REGISTRY、CHANGELOG

## 改了什么
用户反馈编辑界面整体不好用：照片铺满多行、添加按钮位置别扭、「手动更正」虚线框和「这一张」那块都很乱。按用户确认的方案重做三块：
- 实物照片一行横向滚动（scroll-snap，右缘渐隐），「添加」固定在右侧的虚线方块；没照片时条带里写提示。
- 版本卡底部一行 `.cover-bar`：封面状态 +「换封面」（三种方式进 `Collapse`）+「更正资料」开关；原来的「手动更正发行资料」`Details` 与重复的专辑名 / 艺人输入合并进 `ReleaseFix` 面板（`#record-fix`）。编辑已绑定的专辑缺专辑名或艺人时面板自动展开。
- 「这一张」改成 `CopyFields` 分组列表，每行 `CopyField`：左项目名、右当前值；没填的必选行默认展开，值变化后自动收起，点行可再展开。地区、版本说明用 inline 行。

## 出现的问题
- 新组件起初叫 `CopyRow` / `.copy-row`，与艺人页已有的 `.copy-row` 类名冲突；批量改名时还误改了 `WorkDetail.tsx` 里同名的本地函数，已还原。最终命名 `CopyField`。
- 地区下拉放进紧凑行后，列表向上弹出时被外层 `Collapse` 的 `overflow:hidden` 裁掉，release-identification 验收失败。
- 编辑已绑定记录时 `f-title` 可能出现两次（「这一张」和「更正资料」各一份）。

## 怎么解决的
- `Collapse` 增加可选类 `collapse-overflow`：展开动画（`--dur-slow`）结束后用 0 时长关键帧把内层改为 `overflow:visible`，收起时立刻恢复裁剪，动画本身不受影响。只加在地区行、「这一张」整块、已确认版本卡、`#record-fix` 上。
- `creditsInFix` 时「这一张」不挂载 `RecordCredits`，同一 id 只出现一次。
- `ReleaseMetadataFields` 去掉已无人用的 `Details` 包装和 `oldPressing` 参数。
- 放弃的方案：给每行都做成始终展开的表单（就是原来的样子，太长）；把「更正资料」做成单独抽屉（多一层导航，改个年份要来回跳）。

## 可能带来的新问题
- `collapse-overflow` 展开后不裁剪，内容若在收起前变高会短暂溢出，所以只用在确实需要弹出层的地方。
- 「更正资料」收起时版本卡底部比上方多约 12px 空白（卡片 flex gap），视觉上可接受，未处理。
- 已验证：`python3 tools/run_tests.py`（732）、`npm --prefix web test`（258）、typecheck、build、`tools/browser_acceptance.sh` 全部通过；375px 深色截图检查了照片条（有 / 无照片）、版本卡、换封面、更正资料、「这一张」各行、包装展开、地区下拉。

## 过渡检查
- 照片：新缩略图 `ph-in` 缩放淡入；数量增加时条带平滑滚到末尾（减少动态效果时瞬时滚动，缩略图只 `ph-fade`）；「重试上传」在 `Collapse` 里，`useLatched` 保留数字到收起结束。
- `CopyField`：行体 `Collapse` 展开 / 收起；右侧值换了 `key` 淡入；箭头 `Chevron` 旋转；提示换句 `copy-field-hint` 淡入。
- 版本卡：「换封面」的三种方式、从网址输入框、「更正资料」面板都在 `Collapse` 里；按钮箭头随开合旋转。
- `collapse-overflow`：解除裁剪排在展开动画之后，收起时裁剪先恢复再收起，高度过渡不变。
- 减少动态效果：沿用 `Collapse` 与全局 token 的降级（只淡入淡出）。
