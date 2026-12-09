# 2026-12-09 · 设置页改成分组列表

- **作者**：Claude
- **范围**：`web/src/components/SettingsList/`（新）；`pages/SettingsPage.tsx`、`pages/settings/`（`AdvancedSettings`、`RestoreRow` 新；`DataSettings`、`BackupSection`、`ExportSection`、`AccountSettings` 重写；删 `AccountSettings.css`）；`DiscogsSettings`、`AlbumEngineSettings`、`McpSettings`、`AppUpdateSection`、`FeedbackSection` 改成列表行；验收 `engine-plugin-acceptance.mjs`、`oauth-acceptance.mjs`；REGISTRY、CHANGELOG

## 改了什么
用户嫌设置页没有设计感。原来每块都是同一种卡片：标题 + 一段说明 + 几个没边框的按钮，看不出主次和状态。先出草图，用户回「按这个做」。
- 新 `SettingsGroup` / `SettingsRow`：组 = 小标题 + 圆角容器 + 组下说明；行 = 彩色图标块 + 标题 / 副标题 + 右侧状态标签（开启绿 / 待处理橙 / 未启用灰）或数值 + 箭头。行可以是链接、按钮、文件选择，或带 children 时点开在行下原地展开（`Collapse`）。
- 高级：资料来源（MusicBrainz、Discogs、iTunes·Deezer、NDL，各带状态标签；Discogs 点开是令牌表单）、扩展（Album Engine、MCP 点开是原来的全部操作）、关于（版本、汇率缓存、应用更新、反馈）。「匹配如何工作」收进 MusicBrainz 行。
- 数据：顶部备份概览卡（专辑数大字、快照数、状态标签、主按钮「下载完整备份」，备份范围点开看）；下面导出表格（每行即下载）、记录（回收站、最近操作点开）、恢复（红色单独一组，点整行选文件）。
- 账户：登录与安全、安装两组行。
- 功能页的模块选择本来就有设计，没动。

## 出现的问题
- 第一版截图标题字距很宽、颜色发灰：类名前缀 `sl-` 和侧栏账本（`layout.css` 的 `.sl-title` / `.sl-row`）撞了。改用 `sg-`。
- 备份范围那行文字超出卡片左边：全局 `button` 是 `white-space:nowrap` + 居中。行和该按钮都显式改成左对齐、可换行。
- 引擎和 MCP 的验收原来直接点区块里的按钮；现在它们收在行里，验收先点行头展开（`aria-label` 区域名不变）。

## 可能带来的新问题
- 原来一眼可见的说明（MCP 授权列表、引擎说明）现在要点开才看到。
- 已验证：`python3 tools/run_tests.py`（739）、`npm --prefix web test`（265）、typecheck、build、`tools/browser_acceptance.sh` 全过；引擎行内卸载 / 安装用验收实例单独跑通；375px 深色截图四个标签页及展开态。`engine-plugin-acceptance.mjs` 全流程需外部编排，未整套重跑。

## 过渡检查
- 行展开 / 收起：`Collapse`（高度 + 透明度），箭头随之旋转；备份范围同样走 `Collapse`。
- 标签页切换沿用 `TabPanel`；状态标签文字替换不改容器尺寸。
- 减少动态效果：沿用 `Collapse` 的降级。
