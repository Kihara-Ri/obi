# 2026-12-22 · 减少 MCP 上架流程的往返

- **作者**：Claude
- **范围**：`server/domestic_inventory.py`、`mcp_inventory.py`、`mcp_schemas.py`、`mcp_prompts.py`、`mcp_library.py`、`operation_checks.py`、`mcp_editions.py`、`edition_conflicts.py`

## 改了什么

- `list_domestic_inventory` 每件附 medium、label、hasSalesCopy，并可按三项筛选。统计和翻页随筛选结果计算。HTTP 接口不变。
- 上架文案规范要求动笔前先看副本备注，备注只作线索，不进公开文案。
- `save_listing_copy` 回执带 needsReview。
- 换绑发行版的编号比较和报错移到 `edition_conflicts.py`。编号只差大小写、空格或连字符视为相同，保留原写法。

## 出现的问题

给 4 张黑胶写文案时，取了 27 次资料，保存 20 次。备注里已写明再版和全新，Agent 没看到，又去问用户。库存只能整页拉回来自己挑。`CST003` 与 `cst003` 被判为不同，随后又因缺侧标再失败一次。

## 怎么解决的

- 新测试覆盖三项筛选、组合、统计、翻页、无效参数，以及不泄露文案正文。
- 新测试覆盖编号写法不同可保存、真冲突与缺项同时列出、回执的 needsReview。
- `test_mcp_oauth` 的字段白名单按新增的三个字段更新。
- 开发中曾把回执的 needsReview 取错层，结果恒为真，被测试发现后改正。

## 可能带来的新问题

- 翻页时漏带筛选会取到别的副本，工具说明已写明，服务端不拦。
- 没有 `edition:write` 的连接用不了 inspect_copies，看不到备注，仍需询问用户。
- 编号写法不同而保留原值时，本机显示与目录写法不一致，属有意为之。
- 未在真实客户端里比较改动前后的调用次数。

## 过渡检查

不涉及界面。

## 三端检查

只改服务端 MCP，网页、iOS、安卓无改动。

## 关联

D-069 · 2026-12-22-copy-review-flag.md
