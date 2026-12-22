# 2026-12-22 · 旧记录保存文案后误标待复核

- **作者**：Claude
- **范围**：`server/mcp_editions.py`、`tests/test_mcp_library.py`

## 改了什么

`save_listing_copy` 计算资料指纹时，改用 `clean_record` 规整后的记录。

## 出现的问题

给旧副本第一次保存上架文案后，`salesCopy.needsReview` 立刻为 true，原样再存一次才恢复。回执仍显示已核验。

## 怎么解决的

- 旧记录缺少后来新增的发行字段。落库时 `clean_record` 会补齐，指纹却按补齐前的 `releaseInfo` 计算，回读时必然不同。
- 改为先规整再算指纹，与落库内容一致。读取路径不变，已规整记录的指纹不变，现有文案不会因此失效。
- 新增 `test_copy_saved_on_legacy_record_needs_no_review`，在旧代码上失败。同时核对之后改品相仍会标待复核。

## 可能带来的新问题

- 修复前已误标的文案不会自动恢复，核对后原样再存一次即可。
- 若先存文案，旧记录之后因其他原因规整出不同的发行资料，仍会提示复核，属预期。

## 过渡检查

不涉及界面。

## 三端检查

只改服务端，网页、iOS、安卓无改动。

## 关联

D-069 · 2026-12-22-mcp-agent-parity.md
