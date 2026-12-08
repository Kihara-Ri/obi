# 2026-12-08 · 导出清单：生成完分享被 iOS 拒绝

- **作者**：Claude
- **范围**：`web/src/forms/ExportListForm.tsx`、`web/tests/browser/export-list-acceptance.mjs`

## 改了什么
用户手机截图：库存清单（135 张、附实物照片）点「导出 PDF」后底部报英文错误「The request is not allowed by the user agent or the platform in the current context…」。这是 `navigator.share` 的 `NotAllowedError`：iOS 只许在用户点按后很短时间内打开分享面板，生成 PDF（读封面、照片，逐页画）花了好几秒，点按的许可已经过期。
现在 `saveFile` 抛 `NotAllowedError` 时不当错误：留着生成好的文件，提示「PDF 已生成，点「分享 PDF」保存或发送」（warn toast），主按钮文字换成「分享 PDF」，再点一下是新的点按，直接分享这份文件。改了任何选项、利润或手动价格（`options` 与 `asks` 变化）就丢掉这份文件，按钮回到「导出 PDF」重新生成。

## 出现的问题
无法在点按许可内生成完：大清单本来就要几秒。

## 怎么解决的
两步：先生成，过期了再点一次分享。放弃：先打开分享面板再生成（分享面板要求文件在调用时就备好）；放弃：过期时改用 `<a download>`（iOS 主屏模式会用「快速查看」盖住整页且没有返回键，见 core/download 的说明）。

## 可能带来的新问题
- 生成快、点按没过期时照旧一步到位，行为不变。
- 已验证：类型检查、web 测试 244 项；`export-list-acceptance.mjs` 新增一段——把 `navigator.share` 换成第一次抛 `NotAllowedError`，确认不显示错误、按钮变「分享 PDF」，再点后分享的是委托清单文件、抽屉关闭。没有在真机上复现原始报错。

## 过渡检查
- 主按钮只换文字，宽度由底栏布局固定，不引起容器尺寸变化；提示走全局 toast 的进出动画；抽屉关闭沿用原有动画。

## 关联
2026-12-08-export-lists.md、2026-12-08-export-list-polish.md
