# 2026-12-08 · 分享文件时多出一个「文本」文件

- **作者**：Claude
- **范围**：`web/src/core/download.ts`、浏览器验收 `export-list-acceptance.mjs`

## 改了什么
用户截图：导出唱片一览后在「文件」里存下 PDF，同一时间旁边还多出一个叫「文本」的文件。

## 出现的问题
`saveFile` 调 `navigator.share({files: [file], title: name})`。iOS 分享面板把 `title` 当成一段要分享的文字，「存储到文件」时把它另存成一个文本文件。

## 怎么解决的
只传 `files`。`saveFile` 是下载 / 导出共用的，备份、表格导出等走分享面板时同样不再多出文本文件。

## 过渡检查
- 无界面变化。

## 可能带来的新问题
- 发到某些应用（如微信）时分享面板里少了一行标题文字；文件名不变。
- iOS 实机未复测。已验证：`typecheck`、`export-list-acceptance.mjs`（断言分享内容只有 `files`）。
