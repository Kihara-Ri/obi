#!/usr/bin/env bash
# SessionStart 钩子：标准输出会作为上下文交给 AI。取代 ai-kit 的 .ai-kit/hooks/session-context.sh（D-067）。
# 只给索引，不灌全文（2026-12-16 用户定案，见 AGENTS.md「做什么，读什么」）：
# 需要细节时按编号或文件名再去读 DECISIONS / KNOWN-ISSUES / 日志全文。
echo "== 最近 5 条日志（标题，需要时再读全文） =="
ls -1t docs/log/*.md 2>/dev/null | grep -v _TEMPLATE | head -5 | while read -r f; do
  echo "- $f：$(head -1 "$f" | sed 's/^# *//')"
done
echo "== 架构决策索引（全文见 docs/DECISIONS.md） =="
sed -n '/^- D-[0-9]/p;/index:end/q' docs/DECISIONS.md 2>/dev/null | grep -v '已归档'
echo "== 未解决的已知问题（全文见 docs/KNOWN-ISSUES.md） =="
sed -n '/^- I-[0-9]/p;/index:end/q' docs/KNOWN-ISSUES.md 2>/dev/null | grep -v '（已解决）'
echo "== 铁律 =="; cat .ai-kit/rules.md
