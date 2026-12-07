# 2026-12-07 · 搜过的资料长期存盘

- **作者**：Claude
- **范围**：
  - 服务端：新增 `server/lookup_cache.py`；改 `server/routes.py`（`api_album_search`、`api_catalog_artists`、`api_album_versions`、`api_release`）、`server/release_catalog.py`（`release_details` 可传 `fetch`）、`server/context.py`（`Services.lookup_cache`）；新增 `tests/test_lookup_cache.py`。
  - 文档：`CHANGELOG.md`、`docs/界面与功能定案.md`。

## 为什么改
- 用户（找专辑搜「metallica」的截图）：搜索过的信息最好可以保存缓存，变成长期的，这样就可以更快访问，并且不受不稳定的服务影响。

## 原因
- 只有艺人作品分页（`artist-cache/release-groups/`）存了盘；专辑文字搜索、艺人搜索、版本列表、发行版曲目每次都直连 MusicBrainz / Discogs（只有进程内的小缓存，重启即丢），同一个词再搜仍要几秒，资料库限流或断网就报错。

## 改了什么
- `LookupCache`：数据目录 `lookup-cache/<种类>/<键的 sha256 前 24 位>.json`，内容 `{key, ts, value}`，写入走唯一 tmp + replace。
  - 新鲜期内直接返回；过期先去来源取，取到且值得存就覆盖；来源抛错时有旧结果就用旧的，没有才报错。
  - 每种最多 4000 条，超出删最旧（按修改时间）的一成。损坏文件当作缺失。
- 接入：
  - 专辑文字搜索：键是搜索词（NFKC、casefold、合并空格），14 天；有来源失败（`sources` 里不是 found / none）的结果不存。封面照常在取出后再挂。
  - 艺人搜索：30 天（空词照旧直接报错）。
  - 专辑版本：键是 专辑编号 | 专辑名 | 艺人 | 介质，14 天；空列表不存。
  - 发行版详情（曲目）：90 天；介质核对每次照做，只缓存取资料那一步。
- 不进备份，可随时删除重建。前端不用改。

## 过渡检查
- 只改服务端取数，不涉及界面容器变化；结果更快到达，沿用原有的结果出现方式（TabPanel / Collapse）。

## 验证
- `python3 -m unittest tests.test_lookup_cache`（9 项：新鲜期不联网、过期重取、来源失败退回旧结果 / 没存过照常报错、半截结果不存、重启后仍在与损坏文件、搜索词归一、满了删最旧；接口层专辑搜索与艺人搜索在来源失败时用上次结果、有来源失败的结果不存）。
- `python3 tools/run_tests.py`（707 项全部通过）。
- 临时实例实测（第一次 → 第二次）：专辑搜索「master of puppets」5.9 s → 0.002 s；艺人「Metallica」1.9 s → 0.002 s；该专辑的版本 2.2 s → 0.002 s；一个版本的曲目 1.9 s → 0.002 s；`lookup-cache/` 下生成四个种类的目录。
