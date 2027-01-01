<div align="center">

<img src="static/icon-512.png" width="96" height="96" alt="Obi 图标">

# Obi

自托管的个人 CD 收藏与交易账本：**每张实物一条记录，带版本、照片与成本；能整理、能展示，也能记账和出二手**。<br>
单用户、不注册，数据只存在自己的设备上；服务端只用 Python 标准库，Docker 一键启动，没有服务器也能在手机上用。

[![Release](https://img.shields.io/github/v/release/Kihara-Ri/obi?label=Release&color=f0d92e)](https://github.com/Kihara-Ri/obi/releases)
[![License: AGPL-3.0](https://img.shields.io/badge/License-AGPL--3.0-1e2430)](LICENSE)
![Python 3.10+ 零依赖](https://img.shields.io/badge/Python-3.10%2B%20%C2%B7%20%E9%9B%B6%E4%BE%9D%E8%B5%96-3776ab?logo=python&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-compose-2496ed?logo=docker&logoColor=white)
![PWA](https://img.shields.io/badge/PWA-%E5%8F%AF%E5%AE%89%E8%A3%85-5a0fc8)
[![Android](https://img.shields.io/badge/Android-APK-3ddc84?logo=android&logoColor=white)](https://github.com/Kihara-Ri/obi/releases/latest)

[**介绍站**](https://kihara-ri.github.io/obi/) · [**下载安卓 APK**](https://github.com/Kihara-Ri/obi/releases/latest) · [使用说明](使用说明.md) · [部署说明](部署说明.md) · [更新记录](CHANGELOG.md)

</div>

> [!NOTE]
> 截图全部来自仓库自带的固定样本库（21 个虚构副本 + 真实封面），仓库与 git 历史不含任何个人数据。

## 快速开始

> [!TIP]
> **有服务器或 NAS（推荐）**：用 Docker，三行跑起来，数据落在 `./data`。
>
> ```sh
> git clone https://github.com/Kihara-Ri/obi && cd obi
> cp .env.example .env          # 按需填 PUBLIC_ORIGIN / 备份密钥
> docker compose up -d --build  # 打开 http://127.0.0.1:8765
> ```
>
> 升级 `git pull && docker compose up -d --build`；停止 `docker compose down`（数据保留）。

| 你的情况 | 怎么用 |
| --- | --- |
| 有服务器 / NAS | 上面的 Docker；公网访问（HTTPS 反代 + 6 位动态码 + 异地备份）见[部署说明](部署说明.md) |
| 只想在自己电脑上试 | `python3 app.py`（3.10+，零依赖）；Mac 上也可双击 `启动 Obi.command` |
| 只有安卓手机 | 在 [Releases](https://github.com/Kihara-Ri/obi/releases/latest) 下载 `Obi-<版本>.apk` 直接安装，数据存本机、可断网 |
| 只有 iPhone / 其他手机 | 把本机模式静态站点放到任意托管，同一套后端在浏览器里（Pyodide）运行，见[本机模式](部署说明.md#方案三没有服务器本机模式主要给手机) |

<details>
<summary>不用 git 的裸机部署、补丁自动更新、服务器版与本机版互通</summary>

- Releases 里的 `album-ledger.tar.gz` 无需 git，解压即用；裸机可开启[补丁自动更新](部署说明.md#补丁自动更新可选)。
- 本机模式保存时等待 IndexedDB 写入确认，失败时保留页面重试原操作；完整备份恢复若中途中断，下次启动会继续完成。
- 服务器版与本机版（APK / 浏览器）用**完整备份**互通：一边导出，另一边恢复。

</details>

## 它能做什么

库存、委托、想要、查询和艺人目录共用封面缓存。在委托和想要列表点封面，图片在原处展开，专辑信息移到图下。再点封面收起，点标题打开条目。

老版 CD 可用品番查国立国会图书馆。确认实物条码后，Obi 会保存馆藏版次和曲目，下一次扫同码可直接查看本地已确认的版本。

收唱片久了，常见几件麻烦事：同一张专辑买了好几个版本分不清，封面和资料要一条条手抄，买入花了多少、卖出赚没赚说不清，想好好看看自己的收藏，手里却只有一张表格。Obi 把这些放进一个账本：

<p align="center">
  <img src="docs/images/readme/detail.png" width="240" alt="专辑详情">&nbsp;
  <img src="docs/images/readme/ledger.png" width="240" alt="账本">&nbsp;
  <img src="docs/images/readme/transit.png" width="240" alt="海外在途">
</p>

**每张实物一条记录，录入靠条码或品番。** MusicBrainz 和 Discogs 提供实体候选，用品番也可查日本国会图书馆。同码或同号的多个候选由你选择。Deezer 和 iTunes 可以补作品资料，只有数字结果时仍能先记录实物，实体版本留待核对。发行地区可点选，手填与资料库地区分别显示。封面自动匹配，可加实物照片、包装、侧标与笔记。同一专辑的多个副本各自独立。

**买入、出售、利润，算得清。** 手填金额支持人民币和日元，统计统一使用人民币。记录购买日期、渠道、原币金额与额外费用；日元按购买当天欧洲央行汇率折算。二手交易覆盖上架、售出、到账与退款，支持单张或合单；合单逐张定价，平台扣费、寄出运费与打包费整单按张数平摊。**成本缺失显示「待补」，永不当 0**；利润只计成本已知的明细。

**海外周转，运费摊进成本。** 海外库存 → 打包运输 → 在途 → 签收入国内库存 → 售出。运费、打包费和关税可各选人民币或日元，按包裹均摊到每张副本，分摊尾差保证总额不变，签收可回滚。未来发货可先记日元，发货日汇率公布后自动折算分摊。库存可选「最近录入」，让补录的唱片排到最上面。

另有**九种触屏展示**：封面墙、瀑布流、胶片、翻阅、唱片箱、桌面铺开、扇形展开、等距封面墙、环形展架，可按艺人或自建展示组筛选，开启可调速的自动巡游；灯箱默认 2D，装了插件可切 3D 实体。效果见[介绍站](https://kihara-ri.github.io/obi/)。

首次打开时选择使用方式：只整理、只展示，或打开购入 / 交易 / 海外周转。之后可在「设置与备份 → 功能」随时调整，旁边的迷你手机实时预览界面会怎么变。

> [!IMPORTANT]
> **默认保守，关闭不删**：关闭模块只收起入口，不删除、不改写任何副本、包裹、销售、照片和原始金额，重新开启即可继续处理。Obi 是单用户工具，没有注册和多租户；对公网开放时请按[部署说明](部署说明.md)配置 Google Authenticator 动态码登录与 HTTPS。新实例可在网页扫码绑定。

更细的状态模型、日常操作与计算口径见[使用说明](使用说明.md)。

<details>
<summary>实现要点（给好奇的人）</summary>

- **零依赖服务端**：HTTP、路由、SQLite、汇率与封面抓取全部用 Python 标准库；HTTP 路由集中在 `server/http_endpoints.py`，MCP 按业务注册，两者复用业务查询和写入。
- **金额用 Decimal**：服务端计算、字符串传输，前端只用于显示；运费分摊尾差保证总额不变。
- **事务与快照**：所有写入只经 `storage.py` 的事务；每日一致性快照、发布前快照，可配 Litestream 异地复制。
- **同一套后端跑在手机里**：本机模式用 Pyodide 在浏览器里运行与服务器完全相同的业务代码与路由表，平台差异只在 `server/local_entry.py` 抹平；安卓 APK 是这套站点的原生外壳。
- **3D 是插件**：Album Engine 独立安装 / 卸载，未安装时账本、封面、2D 展示、条码与备份完全可用；点 3D 才加载 Three.js 与 GLB，失败回到 2D。见[插件说明](docs/AlbumEngine插件.md)。

```mermaid
flowchart LR
  UI["网页 / PWA<br>React 19 · TypeScript"] --> R["server/<br>路由表 · 登录 · 静态资源"]
  R --> S["storage.py<br>事务 · 审计"]
  R --> D["domain.py<br>领域规则入口"]
  S --> D
  D --> RULES["domain_*.py<br>金额分摊 · 发行与副本校验 · 上架 · 设置"]
  S <--> DB[("SQLite<br>data/")]
  R --> EXT["rates · covers · musicbrainz<br>汇率 · 封面 · 发行资料"]
  LOCAL["本机模式 / 安卓 APK<br>Pyodide 运行同一套后端"] --> IDB[("IndexedDB")]
  AG["外部 Agent"] -->|MCP OAuth / HTTP 令牌| R
  PL["Album Engine 插件<br>3D 实体"] -.->|可选| R
```

</details>

## 给外部 Agent 的接口

支持让有图像识别能力的 Agent 从封面认作品、从实物图核对发行版，并按副本保存上架文案。专辑详情可逐项查看文案，分别复制标题、正文或一键复制全文。不同副本的核版与文案可并发处理。买入、包裹、销售、客户定金与账本分析可分别授权。见 [MCP 实物核版与记账](docs/MCP接入.md#实物核版与记账)。

MCP 通用连接和手工令牌可选「仅查看」「协助管理」「完整管理」，支持自定义权限。默认的协助管理能同步闲鱼商品，不能登记交易。完整管理的写入直接生效，不再逐次确认。

可让支持浏览器的 Agent [按需同步闲鱼](docs/MCP接入.md#按需同步闲鱼)，在不同客户端共享核对结果。无浏览器时仍能查账。

服务器实例提供 **MCP 入口**（`/mcp`），支持 `2026-07-28` 和旧版客户端握手。支持网页授权的客户端发起连接后，由登录 Obi 的所有者审批权限，并可在「设置 → 高级 → MCP 服务」撤销授权。设置中新签发的令牌仅供 MCP 使用，传统 API 脚本通过命令行签发。打开「全部活动」检查来源和结果，并审批核版、文案、买入、包裹、销售和客户计划。

MCP 对话回执用单色图标配合文字显示操作、状态和耗时，默认隐藏回执编号。可在活动详情对照编号，或让原连接用 `get_operation_receipts` 核对。

用户可以直接交代要完成的任务。Agent 在本次委托和已授权的范围内组合工具，再报告结果和待确认事项。场景模板可以作为起点。

| 接口 | 能做什么 | 文档 |
| --- | --- | --- |
| 上架资料包 | 查到实物副本后，一次取出发行资料和按顺序打包的原图，用来写文案、发布 | [Agent 资料包与交易同步](docs/Agent上架接口.md) |
| 国内实物库存 | MCP 每页 200 件，附上架、照片统计和闲鱼同步时效，可只取汇总 | [国内库存接口](docs/Agent上架接口.md#列出国内实物库存) |
| 副本标题与版号更正 | 更正单张实物的两项文字，保留发行版关联与库存状态。独立 OAuth 权限。 | [更正副本](docs/MCP接入.md#更正副本标题和版号) |
| 交易同步 | 回写商品上线、已付款订单、买家收货和实际到账；两项结算事实齐了自动入账 | 同上 |
| 全库 CD 目录 | 全部 CD 作品、真实副本数和识别码，含已售与无买价记录 | [全库 CD 目录](docs/已购唱片查询接口.md#全库-cd-目录) |
| 已购唱片查询 | 按艺人、专辑或编号查有买入依据的副本，含持有、在途和售出历史（只读） | [已购唱片查询接口](docs/已购唱片查询接口.md) |
| 采购评估 | 交一页候选，按近期加权的历史成交、落地成本和库存重复给出预计利润；只返回汇总 | [采购评估接口](docs/采购评估接口.md) |

上架资料包和交易同步需要开启「二手交易」。文案、发布与订单监听由外部系统完成，Obi 只记账。

Mac 上的 Codex 可用[手机审批适配器](docs/MCP接入.md#codex-在-mac审批在-iphone)，在 iPhone Safari 确认目录与委托权限。Agent 和手工选专辑共用目录与保存校验。照片只供识别，要求和备注需单独确认。旧适配器请更新后重新审批，历史修复另行授权。

接入步骤见 [MCP 接入](docs/MCP接入.md) 和 [对外令牌](docs/对外令牌.md)；按场景串起的调用顺序见 [接口场景指南](docs/接口场景指南.md)，介绍站的[「接口」页](https://kihara-ri.github.io/obi/api/)是它的流程轴版本。

## 开发

```sh
tools/setup-hooks.sh                                      # 首次 clone：启用提交 / 推送前的个人数据扫描
npm --prefix web ci && npm --prefix web run build          # 前端产物不进 git，clone 后先构建
python3 tools/preview_samples.py prepare --download       # 固定样本库 + 真实封面（首次），之后直接 python3 tools/preview_samples.py
```

改完后的检查：

```sh
python3 tools/run_tests.py                                # 后端，按模块并行；单模块：python3 tools/run_tests.py test_covers
npm --prefix web run typecheck && npm --prefix web test    # 类型检查与前端单测
tools/browser_acceptance.sh                               # 上架记录与照片下载的浏览器验收（改界面或交易同步时；推送前钩子也会跑）
```

> [!NOTE]
> 改前端必须构建：服务端只认 `static/assets/` 产物。涉及专辑场景的测试一律复用固定样本库（`tools/seed_samples.py`），真实封面见[固定样本真实贴图](docs/固定样本真实贴图.md)。开发标准与红线见 [AGENTS.md](AGENTS.md)，介绍站见 [site/README.md](site/README.md)；应用图标源为 `static/favicon.svg`，改后运行 `python3 tools/build_icons.py`（需 ImageMagick）。

<details>
<summary>目录结构</summary>

```
app.py               入口：CLI / 服务组装 / 启动（HOST / PORT / DATA_DIR / PUBLIC_ORIGIN）
server/              服务组装、路由与工具注册，按业务分包（见 docs/架构规则.md）
obi_core/            不依赖服务层的共享实现，包括封面匹配、来源和请求缓存
contracts/           Python、网页、Swift 共用的介质、金额与状态测试样例
tools/runtime.json   发布包、本机模式与已安装更新器的运行时清单
domain*.py           金额计算与校验（Decimal，纯函数）；上架资料与交易同步的输入契约
storage.py           SQLite 事务与持久化（副本状态 + 包裹 + 销售单 + 审计）
rates.py rate_*.py   历史汇率：ECB 报价、日缓存；financial_rates.py 负责记账前锁定报价
covers.py            封面抓取
musicbrainz.py       发行资料查询（全应用共用节流）；kana.py / cjkvariants.py 只用于标题比对
security.py          登录、会话与限流
backups.py           每日一致性快照
photo_uploads.py     实物照片逐张上传的暂存（保存前不写账本）
twins.py vendor/     3D 插件的宿主侧兼容层 · 引擎导出的纯数据（禁止手改）
web/                 前端源码：React 19 + TypeScript + Vite
static/              PWA 资源；assets/ 与 index.html 是构建产物（不进 git）
plugins/album-engine/  官方插件 ZIP 与哈希目录
android/             原生外壳（本机模式）
deploy/ tools/       systemd / nginx / Litestream 配置 · 发布、打包与样本脚本
site/                介绍站：Astro 静态页，发布到 GitHub Pages（不进镜像与发布包）
tests/               后端测试（固定样本库见 tools/seed_samples.py）
docs/                治理文档、接口文档与开发日志；docs/images/readme/ 是本 README 的截图
data/                运行数据（不进 git）
```

</details>

## 文档

原生 iPhone 客户端可连接同一服务器，从公开目录选专辑、录入实物、交付客户委托并登记到账。副本编辑发生冲突时，可在待处理中对照同步值重新填写。[iPhone 自装与使用](ios/README.md)

- [使用说明](使用说明.md) — 状态模型、日常操作与计算口径；**想知道怎么用从这里进**
- [部署说明](部署说明.md) — Docker / 裸机、HTTPS 公网访问、本机模式、数据容灾
- [更新记录](CHANGELOG.md) — 按功能列出每次发布变化
- [AGENTS.md](AGENTS.md) — 开发标准与红线（agent / 贡献者必读）
- [模块扩展指南](docs/模块扩展指南.md) — 模块契约与验收场景
- [docs/README.md](docs/README.md) — 治理文档索引，另见 [AI 开发复盘](AI开发复盘.md)、[购买渠道图标与 Pi 认证](docs/PI_SHOP_BRANDS.md)

问题与建议请提 [Issue](https://github.com/Kihara-Ri/obi/issues)。

## 许可证

[AGPL-3.0](LICENSE)。可以自由使用、修改和再分发；修改后对外提供网络服务时，需要向使用者公开修改后的源码。

---

<div align="center"><sub><i>收藏有来处，流转有记录。</i></sub></div>
