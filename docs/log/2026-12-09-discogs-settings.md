# 2026-12-09 · 设置里配置 Discogs 令牌

- **作者**：Claude
- **范围**：`server/discogs_settings.py`（新）、`server/discogs_catalog.py`、`server/routes.py`、`app.py`、`server/local_entry.py`；`web/src/components/DiscogsSettings/`（新）、`pages/SettingsPage.tsx`；`tests/test_discogs_settings.py`（新）；`部署说明.md`、`使用说明.md`、REGISTRY、CHANGELOG

## 改了什么
用户提供了 Discogs 个人访问令牌，要求在设置里有合适的位置配置：填了令牌就开启 Discogs 检索。
- 「设置 · 高级」在「发行资料自动匹配」下加「Discogs 检索」：未开启时显示令牌输入框；开启后显示「已开启 · 令牌 …末四位（Discogs 用户名）」和「更换令牌」「移除」（两下确认）。
- `GET/POST /api/settings/discogs`：POST 先用令牌调 Discogs `/oauth/identity` 核对，通过才写 `credentials/discogs.token`（0600）并 `set_token` 立即生效（清检索缓存与冷却）；空串移除，回落到环境变量 `DISCOGS_TOKEN`。响应只含状态、末四位、用户名，不回传令牌。

## 出现的问题
- 账本 `meta` 表会整体进导出 / 备份（`Store.backup`），令牌不能放那里。

## 怎么解决的
- 令牌与 MCP 调用方令牌一样放数据目录 `credentials/`，数据目录由 `store.path` 的父目录得出，不新增服务字段。
- 放弃的方案：只靠 `service.env`——每次改都要登服务器重启。

- 上线后在服务器实查条码 4988017070611：Discogs 返回 It's A Poppin' Time（BVCR-8601~02，JP，2 碟），艺人名带 Discogs 署名变体的「*」（Tatsu Yamashita*），`_artist` 一并去掉。

## 可能带来的新问题
- 令牌失效时检索报「Discogs 访问令牌无效或未设置」，在设置里更换即可。
- 已验证：`python3 tools/run_tests.py`（738）、`npm --prefix web test`（265）、typecheck、build；375px 深色截图（未开启 / 已开启，接口用模拟数据）。

## 过渡检查
- 令牌表单在 `Collapse` 里：开启后收起、点「更换令牌」展开、取消收起；状态行文字替换无容器变化。
- 减少动态效果：沿用 `Collapse` 的降级。
