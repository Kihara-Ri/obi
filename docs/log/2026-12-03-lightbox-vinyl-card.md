# 2026-12-03 · 展示灯箱黑胶卡片与去掉侧标

- **作者**：Claude
- **范围**：`AlbumFlipCard`、`AlbumBackCover`、`GalleryFocusCaption`、`GalleryFocus`、`core/album-back.ts`、`core/vinyl.ts`、`album-flip-card.css`、`tokens.css`；删除 `AlbumObi`、`useCoverTone`、`core/cover-tone.ts` 及其测试

## 改了什么
展示灯箱按介质区分（D-062）：黑胶放大落定后唱片从封套右侧滑出，封底换成分面的纸板封套，规格签多一格「规格」；所有专辑不再画侧标、不再显示侧标格。展示布局里先试做的「黑胶露唱片边缘」被用户撤掉，`GalleryCase` 恢复原样。

## 出现的问题
- 预览页一直是旧包：PWA service worker 缓存，注销后重载才看到新构建。
- 黑胶封底标题第二行下缘被裁：标题在 flex 列里被曲目区挤矮（CD 封底同样存在，只是曲目少时不明显）。
- 多碟黑胶编号带「1-A1」前缀，分面后重复。

## 怎么解决的
- 唱片放在卡片内 `z-index:-1`（卡片本身 `isolation:isolate`），只在 `discOut && !flipped` 时滑出；`discOut` 由 `GalleryFocus` 的 `settled` 状态给，缩放 / 滑入落定（`showFull`）后才置真，所以缩放量的是未平移的卡片位置，落点不偏。黑胶卡片宽度按 1.34 倍收窄，留出唱片露出的位置。
- 标题、艺人加 `flex:none`；`trackSides` 分面时去掉碟号前缀。
- 封底纸板色只在 `.album-back.is-vinyl` 里重设 `--album-inlay-*` 变量指向新的 `--album-jacket-*` token，不复制整套样式。
- 放弃：唱片滑出时另做一层不旋转的标签（多一层 DOM，收益小）。

## 过渡检查
- 唱片滑出 / 收回：`transform` 走 `--slide-ms` `--slide-ease`，同时卡片左移半个露出量，同一时长同一曲线，两者整体居中。
- 翻面：沿用原 3D 旋转；翻到封底时唱片同步收回，翻回封面再滑出。
- 换张：`settled` 先置假，唱片随旧卡收回并随 `.gallery-focus-visual` 一起滑出；新卡滑入落定后再滑出唱片。规格签格数（CD 3 / 黑胶 4）的变化发生在视觉区滑出 / 滑入期间，不单独跳变。
- 打开 / 关闭：打开时等缩放落定再滑出；关闭时唱片与卡片一起在原有淡出里消失，不等收回动画（已确认不跳：卡片和说明一起淡出）。
- 减少动态效果：卡片与唱片 `transition:none`，直接到位。

## 可能带来的新问题
- 样例库里的黑胶都还没核对，真实数据里看不到分面封底；分面排版是用测试样例服务端渲染后临时塞进页面验证的（手机 375 宽）。
- 黑胶唱片在深色灯箱背景上对比较低，只露出纹路和边缘高光。
- 已验证：`npm --prefix web run typecheck`、`build`、`npm --prefix web test`（233 项）、样例库手机宽度下 Meddle / MBDTF 打开、滑出、翻面、换张，Illinois（CD）三格无侧标；`tools/browser_acceptance.sh` 全部通过。

## 关联
D-060 · D-062
