# Obi 介绍站（`site/`）

Obi 的公开介绍页，Astro 生成的纯静态站，发布到 GitHub Pages。与应用本体（`server/`、`web/`、`static/`）完全分开：不进 Docker 镜像，也不进发布包。决策见 [D-044](../docs/DECISIONS.md)。

## 本地预览与构建

```sh
npm --prefix site ci
npm --prefix site run dev      # http://localhost:4321
npm --prefix site run build    # 产物在 site/dist/
npm --prefix site run check    # 检查产物没有内联脚本与样式（CSP）
```

## 规则

- **颜色只来自 token**：直接引用应用的 `web/src/styles/tokens.css`，站点只在 `site/src/styles/tokens.css` 补充排版和间距变量，不写字面量颜色（`.ai-kit` 设计检查覆盖 `site/src`）。
- **CSP 无内联**：页面头部带 CSP meta；样式外链、脚本是外链 ES module。
- **开屏动画**：`components/Intro.astro` + `scripts/intro.ts`，素材是应用图标拆出的三层 `public/intro/{back,record,sleeve}.svg`（品牌素材，颜色与 `static/favicon.svg` 一致，改图标时同步）。每个会话只播一次（sessionStorage），减少动态效果时不出现，点击或按键跳过；没有脚本时 2.5 秒后自动隐藏。
- **封面墙只用像素图**：上墙的专辑由 `cover-wall.json` 决定——顺序即上墙顺序，`show:false` 留在清单但不上墙，`size`/`colors` 调像素精度；`cover` 填图片网址或相对 `site/` 的本地路径。改完运行 `python3 site/scripts/pixel-covers.py`，生成 `public/covers/*.png` 与 `src/covers.json` 后一起提交。只放真实专辑；原图只缓存在 `site/.cover-cache/`（不进仓库）；不放个人数据。
- **「接口」页**：`pages/api.astro` + `components/ApiToc.astro`（汇总栏）、`ApiTool.astro`（MCP 工具）、`ApiGroup.astro`（HTTP 路由组）、`ApiFields.astro`；数据在 `lib/api-mcp.ts`、`lib/api-http.ts`、`lib/api-app.ts`，逐条对照 `server/routes.py`、`server/mcp_tools.py`、`server/mcp_prompts.py`，与 `docs/HTTP接口一览.md`、`docs/MCP接入.md` 同步，改一处要改另一处。
- **少字**：每个区块只留标题、短标签和必要的命令。

## 发布

推送到 `main` 且改动了 `site/` 或 `web/src/styles/tokens.css` 时，`.github/workflows/site.yml` 自动构建并发布。首次使用要在仓库 Settings → Pages 把 Source 设为 **GitHub Actions**；自定义域名也在那里绑定，不在仓库里提交 `CNAME`。

## 首页交互登记与回归

- `Promises.astro` 的 `#ledger` 复用封面墙像素图。A 面批量采购与 B 面交易管理共用 `lib/ledger-demo.ts` 的内存示例。金额为人民币分，未连接账本。两侧的加减、入库、返回调整、收尾款、合并发货、确认收货和重置均可用键盘操作，文字和步骤序号标识状态。
- 在宽屏、手机和减少动态效果下，从导航进入，增减同款与费用到边界，核对分摊尾差、入库锁定、尾款、运费、到账及重置。检查数值替换、步骤进度和反向操作的起点、中间帧、终点，切换宽窄布局时保持当前数据。发布新版时核对批量采购的版本说明。
- `DemoAmount.astro` 是双面账本共用的数量与费用加减控件，原生按钮按项目标明增减，禁用态与上下限同步。
- `Promises.astro` 的双面演示扩展为「找盘与委托」「采购与交易」。`Discovery.astro` 使用已有的封面墙目录，示例报价不代表在售商品。按作品查找，不限版本；两位虚构客户独立保留进度。委托情景每单只交付一张，多买的同款留库。直接进入采购仍可演示原有整批出售。
- 回归覆盖查艺人/专辑、空结果、替换作品、选择报价、切客户、调价格与定金、入库、交付、尾款、合寄、到账和重置。签收前后切回委托核对状态。检查双向换面、报价选择、进度与长标题，窄屏、宽屏和减少动画均检查。
- `ShopDemo.astro` 和 `scripts/shop-demo.ts` 在找盘与采购之间展示逛店查重与扫码核版。三张示例盘只用像素封面，条码、候选和实物标签均为演示，不调用相机。点击模拟扫码，重复扫码计一次。比对编号后选发行版和侧标，核对结果随委托进入采购和交易。
- 回归检查未扫、在库、买过、未匹配、重复、扫错盘、核版不符、侧标选择、确认、切换客户、换货源、重开和重置。三段切换、扫码线、提示文字和进度线验证正反向与减少动态效果。
