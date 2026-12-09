# 2026-12-09 · Discogs 检索需要令牌：没配就不查

- **作者**：Claude
- **范围**：`server/discogs_catalog.py`、`server/release_catalog.py`、`app.py`、`server/local_entry.py`；`tests/test_discogs_catalog.py`；`部署说明.md`、CHANGELOG

## 改了什么
用户反馈条码 4988017070611（山下达郎，RCA 日版）查不到，界面一直是「资料库暂时不可用（Discogs 暂时不可用）」+「重试」。
直接核对：MusicBrainz、Deezer、iTunes 都没收录这个条码；Discogs 的 `database/search` 对匿名请求一律返回 401（"You must authenticate"），所以 Discogs 从来没查成过。
`DiscogsCatalog` 加可选 `token`（环境变量 `DISCOGS_TOKEN`），带上 `Authorization: Discogs token=…`；没有令牌时 `searchable` 为假，`ReleaseCatalog.backups` 不列 Discogs。401 报「Discogs 访问令牌无效或未设置」。

## 出现的问题
- Discogs 每次都算「出错」，前端 `outcomeOf` 遇到「没有候选 + 有来源出错」判为「暂时不可用」并自动重试，各家都查不到的条码永远走不到「查不到 → 改输唱片编号 / 手动录入」。

## 怎么解决的
- 没令牌就不把 Discogs 当来源，查询结果只剩真正查过的来源，查不到就是查不到。
- 发行版详情（`/releases/<id>`）是公开接口，不受影响。
- 放弃的方案：把 401 当「none」——会掩盖令牌失效；令牌由用户自己在 Discogs 生成并写进服务器 `service.env`，不由我们代填。

## 可能带来的新问题
- 没配令牌时 Discogs 独有的条目查不到（之前其实也查不到）。
- 已验证：`python3 tools/run_tests.py`（735）通过；本机实查此条码：来源只剩 MusicBrainz / Deezer / iTunes。

## 过渡检查
- 只改服务端来源列表，界面容器没有变化；「查不到」后换成唱片编号输入沿用原有过渡。
