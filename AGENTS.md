# Obi · 项目标准（所有 agent 必读，违反红线的改动一律不接受）

个人 CD 收藏与交易账本：Python 标准库后端 + React/TS 前端 + SQLite，单用户；另有 iOS 原生客户端，安卓是网页版的 WebView 外壳。
仓库是**可分享的框架**：不含任何个人数据（个人数据在 `data/`，未跟踪），别人克隆后 `docker compose up -d --build` 即可开自己的实例。

本文件只放红线、收尾要求和「做什么读什么」的索引。细则按任务去读对应文档，不必开工前通读所有文档；与本文件冲突的旧做法以本文件为准。
动手前先核对已有组件、所有使用入口与历史触发条件，避免再次要求用户提醒已定规则。

## 红线

1. **服务端零第三方运行依赖**（纯标准库）。工具脚本可用标准库 + 已装库（如 PIL）。
2. **绝不触碰 `data/` 下已有数据**：代码只经 `storage.py` 的事务写库；任何脚本不得直接改 `data/*.sqlite3`。**仓库与 git 历史不得包含任何个人数据**（采购记录、成交截图、密码、域名、ssh 主机名等）。克隆后执行 `tools/setup-hooks.sh` 启用钩子；三道防线见 [架构规则](docs/架构规则.md)「个人数据的三道防线」。
3. **金额语义**：服务端 Decimal、字符串传输；前端 `Number()` 仅用于显示。**成本缺失 = null，永不当 0**；利润只计成本已知的明细；分摊尾差保证总额不变。
4. **CSP 无内联**：不用内联 `<script>`/`<style>`；前端只用 ES module；外部资源仅限 CSP 白名单域。
5. **行为不变的重构必须零行为、零视觉变化**。业务口径、文案、交互有任何拿不准的，先问用户，不自作主张。
6. **容器变化必须平滑过渡（2026-12-01 用户定案）**。任何容器的信息、形状、大小或位置变化（展开收起、出现消失、增删条目、内容替换、改尺寸圆角、换位置）都要平滑过渡，被挤开的兄弟元素也要顺势移动。当次日志写「## 过渡检查」，钩子 `tools/check_motion_log.py` 机检；实现与验收细则见 [架构规则](docs/架构规则.md)「容器过渡的实现与验收」。
7. **三端同步（2026-12-16 用户定案）**。界面与显示规则的改动，网页和 iOS 同一次改完、各自验证；安卓随网页走，但只有打正式版才会下发（D-022/D-023）。对照表 `ios/Design/components.json`，当次日志写「## 三端检查」，钩子 `tools/check_parity_log.py` 机检。

## 做什么，读什么

| 任务 | 先读 |
| --- | --- |
| 加接口、加页面、加表单、动目录或分层 | [架构规则](docs/架构规则.md) |
| 改界面或交互 | [界面与功能定案](docs/界面与功能定案.md)（开头「贯穿原则」+ 对应小节；与定案冲突的改动先问用户）、[组件注册表](web/src/components/REGISTRY.md)；动状态栏、缩放、滑动返回、长按、键盘、视口时加读 [PWA与触屏规范](docs/PWA与触屏规范.md) |
| 改 iOS | [ios/README.md](ios/README.md)、[网页 ↔ SwiftUI 对照](ios/Design/Components.md) |
| 写测试、跑验收、需要测试数据 | [验证与验收](docs/验证与验收.md) |
| 部署、打版本、动 Docker 或安卓外壳 | [发布与运维](docs/发布与运维.md) |
| 动 3D、插件、购买渠道图标 | [AlbumEngine插件](docs/AlbumEngine插件.md)、[PI_SHOP_BRANDS](docs/PI_SHOP_BRANDS.md) |
| 对外接口、令牌、MCP | [文档索引](docs/README.md) 里的「契约」类 |
| 碰到和过去决定有关的问题 | 在 [DECISIONS](docs/DECISIONS.md)、[KNOWN-ISSUES](docs/KNOWN-ISSUES.md)、[AI开发复盘](AI开发复盘.md) 里按关键词搜，不必通读；复盘里的「待核查」是证据边界，不是已验证的故障 |

## 每次改动的收尾

- 验证：`python3 tools/run_tests.py`；改了 `web/src` 跑 `npm --prefix web run typecheck && npm --prefix web run build` 和 `tools/browser_acceptance.sh`；改了 `ios/` 跑 `cd ios/ObiKit && swift test`。界面改动要在手机尺寸实测。具体见 [验证与验收](docs/验证与验收.md)。
- 新增 `docs/log/日期-slug.md`：改了什么、问题、解决、新风险，界面改动加「过渡检查」「三端检查」两节。改动写进 `CHANGELOG.md` 的「## 未发布」。
- `README.md`、`使用说明.md`、`部署说明.md` 与实际行为同步；新增、改名或删除 `docs/*.md` 同步 [docs/README.md](docs/README.md)。

## 工程纪律（ai-kit，铁律见 [.ai-kit/rules.md](.ai-kit/rules.md)）

- 颜色只经 token（D-002）；单文件不超过 200 行；组件文件顶部写用途注释。存量超长文件见 `.ai-kit/legacy.txt`，动到时顺手拆分并移出。
- 新建 UI 前先查组件注册表，相似组件扩展 props，不新建近似品；新组件先登记。
- 提交前钩子 `tools/hooks/pre-commit` 依次跑数据泄漏扫描、文档检查、过渡检查、三端检查和 ai-kit 检查；推送前钩子按改动范围再跑验收。与本文件红线冲突时以红线为准。
