# 决策索引、归档、开工钩子瘦身与文档过时提示

接 AGENTS.md 精简（2026-12-16-agents-slim.md），按用户同意的后续三步落实，决策记为 D-067。

- `tools/doc_index.py`：在 DECISIONS 与 KNOWN-ISSUES 顶部生成一行一条索引（标题 + 非「生效中」的状态，已解决的问题标「已解决」），`--check` 只检查。`check_docs.py` 校验索引最新，正文改了不跑 doc_index 就失败。
- 6 条整条被 D-047 取代的决策（D-012、013、029、030、031、045）原文移到 `docs/DECISIONS-归档.md`；`check_docs.py` 认归档里的编号，索引里标「已归档」。部分被取代的决策（如 D-010、D-022）仍留在原处。
- 会话开始钩子：原来是 ai-kit 的 `.ai-kit/hooks/session-context.sh`，注入最近 3 篇日志前 30 行与 DECISIONS、KNOWN-ISSUES 全文，约 62KB。套件升级会覆盖 kit-files 里的文件，所以不改它，改为项目自己的 `tools/session_context.sh`，`.claude/settings.json` 指向它：只输出最近 5 条日志标题、决策索引、未解决问题和铁律，约 14KB（铁律占 6.7KB）。
- `tools/doc_freshness.py`：规范文档开头写「> 对应代码：`…` · 最后核对：日期」，对应代码在该日期后有提交就打印提示，不拦提交，由 `check_docs.py` 调用。先给架构规则、验证与验收、发布与运维、HTTP接口一览、MCP接入五篇加了这一行。
- 验证：把 MCP接入 的核对日期临时改早，提示出现；手改一条索引，check_docs 报「索引过时」，重新生成后 0 处问题；`tests.test_docs_governance` 通过。

新风险：AI 只看索引标题决定是否读决策全文，标题含糊的决策可能被漏读（D-067 写了重新评估条件）。过时提示依赖文档里登记的代码路径，路径登记得太粗会一直提示，太细会漏。

## 过渡检查

无容器变化（只改文档与工具）。

## 三端检查

不涉及界面代码。
