# 2026-12-01 · 艺人页作品详情展开等容器变化改为平滑过渡

- **作者**：Claude
- **范围**：`web/src/components/ArtistCatalog/`（`ArtistWorkItem`、`WorkDetail`、`WorkBadge`、`ArtistCatalog` 及其 CSS，新增 `CopyList`）、`web/src/core/flip.ts`（新）、`web/src/components/ArtistProfile.tsx`、`web/src/hooks/useLatched.ts`（新）、`web/src/styles/artists.css`、文档

## 改了什么
用户真机反馈（v3.16.0-5-gb73e38d）：点开作品时，副本卡片、「关联其他副本」和 MusicBrainz 链接是直接跳出来的。用户要求每一个容器在信息、形状、大小或位置变化时都要有平滑效果。

- 作品详情放进 `Collapse`（高度 0fr↔1fr，同时淡入淡出），展开和收起都平滑，下面的作品行顺势移动。详情第一次点开才渲染，之后保持挂载，这样收起时也有动画。
- 「关联其他副本」、未关联副本列表、待确认框、我的副本、「还没有副本」提示、目录的读取、核对和出错提示，出现或消失都用 `Collapse`。区块清空时由 `useLatched` 保留原内容，等收完再消失，避免先变空再塌下去。
- 新增 `CopyList`：列表增删一行时，这一行的高度从 0 展开（或收到 0）并淡入淡出，被移走的行播完动画才卸载。确认「是这张」后，那张卡片从待确认框收起，在我的副本里展开。
- 收藏标记变化（如 待确认 → ✓ 1 张）时，新标记淡入放大；首次渲染不播。未收藏的淡化程度渐变；换分类或筛选时列表淡入。桌面点开作品时，背景和内边距渐变。
- 时长和缓动只用 `--dur`、`--dur-slow`、`--ease-out`、`--ease-soft`。`prefers-reduced-motion` 时由 base.css 全局关闭动画；`CopyList` 这时直接增删，不等 animationend。

## 出现的问题
- 第一版 `useLatched` 把值存在 state 里。传进来的是每次渲染新建的数组，结果无限重渲染（React #301），页面白屏。改用 ref 后解决。
- 验证时浏览器面板处于隐藏状态，不出帧，过渡停在起点，逐帧取样测不出中间值。

## 怎么解决的
- 用 Web Animations API 取页面上的过渡，暂停后把 currentTime 依次设到 0/70/140/210/280ms，量容器高度和下一行的位置。

## 可能带来的新问题
- 桌面 FLIP 期间，变窄的作品会短暂盖在邻居上面（z-index 1），约 0.28 秒。
- 每个作品行多一个空的 `Collapse` 容器（详情没点开过就不渲染）。

## 验证
- typecheck、`npm --prefix web test`（219 项）、build、后端全量测试（648 项）、`tools/browser_acceptance.sh` 都通过。后端测试和验收脚本同时跑时，`test_web_app`、`test_auth_setup` 会因争用失败，分开跑都通过。
- 样本库预览，手机 375×812：
  - 展开 Dark Side：下一行位置 228 → 432 → 492 → 508 → 512，收起时反向，没有跳变。
  - 「关联其他副本」的展开和收起都连续。
  - Meddle 点「是这张」：待确认框 205 → 58 → 14 → 0，我的副本 0 → 49 → 80 → 93，标记淡入为「✓ 1 张」。「取消关联」反向同样连续，播完后没有残留行。
  - 浅色和深色都在动画结束后截图，console 没有新的错误。

## 过渡检查

逐项列出这次改动涉及的艺人页容器：哪里会变（信息、形状、大小、位置），用什么过渡。时长和缓动只用 token；`prefers-reduced-motion` 时由 base.css 全局关闭。

| 容器 | 变化 | 过渡 |
|---|---|---|
| 作品详情（`ArtistWorkItem` 里的 `Collapse`） | 点开 / 收起，高度 0 ↔ 内容高 | `Collapse`：grid-template-rows 0fr↔1fr `--dur-slow --ease-out`，opacity `--dur --ease-soft`；收起时详情保持挂载 |
| 下面的作品行 | 被详情挤开 / 收回，位置变化 | 随上一行 `Collapse` 的高度连续移动，不单独加动画 |
| 同时切换另一部作品 | 旧的收起、新的展开，新行位置上移 | 两个 `Collapse` 同时过渡，位置连续 |
| 「关联其他副本」列表 | 展开 / 收起 | 内层 `Collapse`；按钮文字「关联其他副本 · N ↔ 收起」直接替换，按钮占满整行宽度，所以宽度不变 |
| 「关联其他副本」整块 | 可关联副本变成 0 时消失 | 外层 `Collapse` + `useLatched` 保留原内容收起 |
| 待确认框 `.work-confirm` | 出现 / 最后一张确认后消失 | `Collapse` + `useLatched` |
| 我的副本列表 | 从无到有 / 清空 | `Collapse` + `useLatched` |
| 「还没有这部作品的副本」提示 | 出现 / 消失 | `Collapse` |
| 副本卡片（待确认、我的副本、关联其他副本、未关联副本四个列表） | 增删一行、在列表间移动 | `CopyList`：行 grid-template-rows 0fr↔1fr + opacity 关键帧 `--dur-slow --ease-out`；移走的行播完才卸载；行距放在行内，所以收起时连同行距一起归零 |
| 区块间距 | 区块收起后间距要一起消失 | `.work-sec` 的 margin 写在 `Collapse` 里面，不用 flex gap（收起的空容器也会占 gap） |
| 收藏标记 `.work-state` | 待确认 ↔ ✓ N 张 ↔ 曾收藏 / 无、张数变化 | 换 key 重挂，`badge-in`（opacity + scale `--dur-slow --ease-out`）；首次渲染不播 |
| 作品行淡化（`.is-none`） | 收藏状态变化导致封面透明度、阴影、标题颜色变化 | transition opacity / box-shadow / color `--dur --ease-soft`（字重是离散的，不过渡） |
| 目录提示行（读取进度、正在核对、资料库繁忙、出错） | 出现 / 消失 | 各自的 `Collapse` + `useLatched`；进度数字只是文字更新，不过渡 |
| 作品列表 `.work-list` | 换分类或筛选，内容整体替换 | 换 key 重挂，`list-in` 淡入 `--dur --ease-soft` |
| 未关联的本地副本列表（`ArtistProfile`） | 展开 / 收起，行增删 | `Collapse` + `CopyList` |
| 桌面：点开的作品 `.artist-work.expanded` | 背景、内边距、封面尺寸变化 | transition padding / width `--dur-slow --ease-out`，background-color `--dur --ease-soft` |
| 桌面作品网格（点开 / 收起、进出「选作品」） | 点开的作品改占整行，其余作品换行换位 | FLIP（新增 `core/flip.ts`）：渲染时 DOM 还是旧布局，先记各作品位置，提交后用 WAAPI 把位置变了的作品从旧位置 translate 回新位置；变宽的那部作品用 clip-path 从旧尺寸裁切展开，变窄的作品宽度从旧值收到新值。时长、缓动读 `--dur-slow`、`--ease-out` |
| 「选作品」提示条 ↔ 收藏筛选分段 | 互相替换 | 两者叠在同一个 grid 格里交叉淡化（opacity `--dur --ease-soft`），格子高度取两者最大值，切换时高度不变；提示条的文字用 `useLatched` 保留到淡出结束；吸顶改由外层格子承担 |

**验证方式说明**：浏览器面板隐藏时不出帧，过渡看起来像是瞬间完成。这次用 Web Animations API 暂停过渡，逐点设 currentTime 量取数值（见「验证」）。要看实际观感，需要面板可见，或在无头 Playwright 里看。桌面 FLIP 和交叉淡化在无头 Chromium（1280×900）里逐帧取样：
- 点开第 5 部作品（Dark Side）：它的位置 (736,479) → (630,616) → (575,686) → (558,709) → (555,713)，裁切右侧 544 → 226 → 61 → 9 → 0px；下一部作品的 y 是 480 → 855 → 1050 → 1112 → 1123。
- 收起 Dark Side：宽度 707 → 281 → 194 → 168 → 163，位置连续回到原格。
- 进「选作品」：提示条透明度 0 → 0.31 → 0.91 → 1，筛选 1 → 0.69 → 0.09 → 0，格子高度一直是 48；点开着的 Meddle 宽度 707 → 389 → 225 → 177 → 163。取消时反向，同样连续。
- 页面没有脚本错误。

## 关联
`2026-11-30-artist-owned-works.md`
