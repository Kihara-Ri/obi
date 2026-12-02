#!/usr/bin/env python3
"""提交前检查（AGENTS.md 红线 6）：暂存区改了 web/src，就必须同时暂存一篇 docs/log/*.md，且日志里有「过渡检查」一节。

这一节逐个列出本次改动中信息、形状、大小或位置会变化的容器，以及每一处怎么做平滑过渡；
确实没有容器变化也要写「无容器变化」。git commit -n 可以绕过，但绕过等于违反红线。
"""
import subprocess
import sys

HEADING = '过渡检查'


def staged() -> list[str]:
    out = subprocess.run(['git', 'diff', '--cached', '--name-only', '--diff-filter=ACMR'],
                         capture_output=True, text=True, check=True).stdout
    return [p for p in out.splitlines() if p]


def staged_text(path: str) -> str:
    return subprocess.run(['git', 'show', f':{path}'], capture_output=True, text=True, check=True).stdout


def main() -> int:
    files = staged()
    if not any(p.startswith('web/src/') for p in files):
        return 0
    logs = [p for p in files if p.startswith('docs/log/') and p.endswith('.md')]
    if any(HEADING in staged_text(p) for p in logs):
        return 0
    print('✗ 这次提交改了 web/src，但暂存的 docs/log/*.md 里没有「过渡检查」一节（AGENTS.md 红线 6）。\n'
          '  逐个写出本次改动中信息、形状、大小或位置会变化的容器，以及每一处怎么平滑过渡；'
          '没有容器变化就写「无容器变化」。', file=sys.stderr)
    return 1


if __name__ == '__main__':
    sys.exit(main())
